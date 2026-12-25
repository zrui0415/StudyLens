import ActivityKit
import Combine
import CoreMedia
import Foundation
import ScreenCaptureKit
import UIKit

@MainActor
final class Session: NSObject, ObservableObject {
    static let shared = Session()
    enum Phase { case idle, choosing, connecting, ready, reading, answering, stopping }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message = "等待开启共享"
    @Published private(set) var recognized = ""
    @Published private(set) var partial = false
    @Published private(set) var ai = AISettings.load()
    @Published private(set) var filter = TextFilter.load()
    var sendingEnabled: Bool { ai.enabled && !filter.previewOnly }
    func applyFilter(_ value: TextFilter) {
        value.save()
        filter = value
    }
    @Published private(set) var lastIssue = ""
    @Published private(set) var submitted = ""
    private var pendingAI: Task<Void, Never>?
    func applySettings(_ value: AISettings) { ai = value }
    @Published private(set) var islandNote = ""
    @Published private(set) var islandStatus = "未启动"
    @Published private(set) var testing = false
    @Published private(set) var allowed = ActivityAuthorizationInfo().areActivitiesEnabled
    let extensionPresent: Bool = {
        guard let folder = Bundle.main.builtInPlugInsURL,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return false }
        return files.contains { $0.pathExtension == "appex" &&
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("LensIsland").path) }
    }()
    private var observer: Task<Void, Never>?
    private var waitingForActive = false
    private var didCleanOldActivities = false
    @Published private(set) var symbol = "–"
    var isRunning: Bool { phase == .ready || phase == .reading || phase == .answering }

    private var current: SCStream?
    private var output: FrameReader?
    private var token: UUID?
    private var island: Activity<SessionAttributes>?
    private var resetTask: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var updates: Task<Void, Never>?

    func choose() {
        guard phase == .idle, !testing else { return }
        phase = .choosing
        message = "请在系统面板确认共享整个屏幕"
        islandNote = ""
        let picker = SCContentSharingPicker.shared
        var config = SCContentSharingPickerConfiguration()
        config.showsMicrophoneControl = false
        picker.defaultConfiguration = config
        picker.add(self)
        picker.isActive = true
        picker.present()
    }

    private func closePicker() {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
    }

    private func cancelChoice(_ detail: String) {
        guard phase == .choosing else { return }
        closePicker()
        phase = .idle
        message = detail
    }

    private func begin(_ filter: SCContentFilter) async {
        guard phase == .choosing else { return }
        phase = .connecting
        message = "正在建立共享"
        let config = SCStreamConfiguration()
        config.width = 1290
        config.height = 2796
        config.capturesAudio = false
        let source = SCStream(filter: filter, configuration: config, delegate: self)
        let reader = FrameReader { [weak self] id, text in
            Task { @MainActor in self?.finish(id, text) }
        }
        current = source
        output = reader
        do {
            try source.addStreamOutput(reader, type: .screen, sampleHandlerQueue: reader.queue)
            try await source.startCapture()
        } catch {
            if current === source {
                await cleanUp("共享失败，请检查系统权限或设备限制")
            }
            return
        }
        guard current === source else { return }
        phase = .ready
        message = "共享中，等待识别"
        startIsland(test: false)
        expiry = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 600_000_000_000) } catch { return }
            await self?.stop()
        }
    }

    func read() {
        guard phase == .ready, let output else { return }
        resetTask?.cancel()
        let id = UUID()
        token = id
        recognized = ""
        partial = false
        lastIssue = ""
        submitted = ""
        phase = .reading
        publish("…", "正在识别")
        output.arm(id, filter: filter)
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
            guard let self, self.token == id else { return }
            self.output?.arm(nil)
            self.token = nil
            self.phase = .ready
            self.report(FilterIssue.timeout)
        }
    }

    private func finish(_ id: UUID, _ result: Result<Reading, FilterIssue>) {
        guard phase == .reading, token == id else { return }
        timeout?.cancel()
        token = nil
        phase = .ready
        let reading: Reading
        switch result {
        case .success(let value): reading = value
        case .failure(let issue):
            report(issue)
            return
        }
        recognized = reading.question
        partial = reading.partial
        if sendingEnabled {
            solve(recognized, id: id)
        } else if filter.previewOnly {
            flash("✓", "已筛选，未发送。请在拾题查看")
        } else if reading.sample {
            flash("B", "内置样题匹配成功")
        } else {
            flash("✓", "已筛选 \(recognized.count) 个字符，可在拾题内核对")
        }
    }

    private func solve(_ question: String, id: UUID) {
        do {
            let request = try ai.makeRequest(question)
            submitted = question
            token = id
            phase = .answering
            publish("…", "正在答题")
            pendingAI = Task { [weak self] in
                do {
                    let answer = try await AnswerService.answer(request)
                    guard let self, !Task.isCancelled, self.phase == .answering, self.token == id else { return }
                    self.phase = .ready
                    self.token = nil
                    self.flash(answer, "")
                } catch {
                    guard let self, !Task.isCancelled, self.phase == .answering, self.token == id else { return }
                    self.token = nil
                    self.phase = .ready
                    self.report(error)
                }
            }
        } catch { report(error) }
    }

    private func report(_ error: Error) {
        lastIssue = error.localizedDescription
        flash("?", "请在拾题中检查")
    }

    func prepare() async {
        guard !didCleanOldActivities else { return }
        didCleanOldActivities = true
        for old in Activity<SessionAttributes>.activities where old.id != island?.id {
            await old.end(nil, dismissalPolicy: .immediate)
        }
    }

    func foreground() {
        allowed = ActivityAuthorizationInfo().areActivitiesEnabled
        if waitingForActive && isRunning && island == nil {
            startIsland(test: false)
        } else if let island {
            observe(island.activityState, id: island.id)
        }
    }

    func testIsland() {
        guard phase == .idle, !testing else { return }
        startIsland(test: true)
    }

    func retryIsland() {
        guard isRunning, island == nil else { return }
        startIsland(test: false)
    }

    var canRetry: Bool { isRunning && island == nil }

    func endTest() async {
        guard testing, let test = island else { return }
        observer?.cancel()
        island = nil
        await test.end(nil, dismissalPolicy: .immediate)
        testing = false
        islandStatus = "测试已结束"
        islandNote = ""
    }

    private func observe(_ state: ActivityState, id: String) {
        guard id == island?.id else { return }
        switch state {
        case .active: islandStatus = "系统已启动"
        case .pending: islandStatus = "等待系统启动"
        case .stale: islandStatus = "等待更新"
        case .ended, .dismissed:
            islandStatus = state == .ended ? "活动已结束" : "活动已移除"
            island = nil
            testing = false
            islandNote = ""
        @unknown default: islandStatus = "状态未知"
        }
    }

    private func startIsland(test: Bool) {
        guard island == nil else { return }
        waitingForActive = false
        islandNote = ""
        allowed = ActivityAuthorizationInfo().areActivitiesEnabled
        guard extensionPresent else {
            islandStatus = "未找到灵动岛扩展"
            islandNote = "请检查重签后的 IPA 是否保留 LensIsland.appex。"
            return
        }
        guard allowed else {
            islandStatus = "权限未开启"
            islandNote = "在系统设置中允许拾题显示实时活动，然后返回重试。"
            return
        }
        guard UIApplication.shared.applicationState == .active else {
            waitingForActive = !test
            islandStatus = "等待拾题回到前台"
            return
        }
        do {
            let state = SessionAttributes.ContentState(symbol: test ? "OK" : symbol,
                message: test ? "灵动岛测试 · 未共享屏幕" : message)
            let activity = try Activity.request(attributes: SessionAttributes(),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)),
                pushType: nil)
            island = activity
            testing = test
            if test { islandNote = "上滑回主屏幕查看 OK，也可以锁屏查看拾题卡片。返回后点结束测试。" }
            observe(activity.activityState, id: activity.id)
            observer?.cancel()
            observer = Task { [weak self] in
                for await state in activity.activityStateUpdates {
                    guard !Task.isCancelled else { return }
                    self?.observe(state, id: activity.id)
                    if state == .ended || state == .dismissed { return }
                }
            }
        } catch {
            let failure = error as NSError
            let reason = (error as? ActivityAuthorizationError).map { String(describing: $0) }
                ?? failure.localizedDescription
            islandStatus = "启动失败"
            islandNote = "\(reason) · \(failure.domain) (\(failure.code))"
            if let cause = error as? ActivityAuthorizationError, case .visibility = cause {
                waitingForActive = !test
            }
        }
    }

    private func publish(_ value: String, _ detail: String) {
        message = detail
        symbol = value
        guard let island else { return }
        let state = SessionAttributes.ContentState(symbol: value, message: detail)
        let previous = updates
        updates = Task {
            await previous?.value
            await island.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(value == "–" ? 600 : 30)))
        }
    }

    private func flash(_ value: String, _ detail: String) {
        publish(value, detail)
        let nanos = UInt64(min(30, max(3, ai.seconds))) * 1_000_000_000
        resetTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: nanos) } catch { return }
            guard let self, self.phase == .ready else { return }
            self.publish("–", "共享中，等待识别")
        }
    }

    func stop() async {
        if testing { await endTest(); return }
        if phase == .choosing { cancelChoice("已取消"); return }
        guard isRunning, let source = current else { return }
        phase = .stopping
        message = "正在停止共享"
        disarm()
        do { try await source.stopCapture() }
        catch {
            guard current === source else { return }
            phase = .ready
            publish("!", "停止未确认，请从系统共享控件结束")
            return
        }
        if current === source { await cleanUp("已结束共享") }
    }

    private func disarm() {
        token = nil
        pendingAI?.cancel()
        pendingAI = nil
        lastIssue = ""
        submitted = ""
        output?.arm(nil)
        resetTask?.cancel()
        timeout?.cancel()
        expiry?.cancel()
        recognized = ""
        partial = false
    }

    private func cleanUp(_ detail: String) async {
        phase = .stopping
        waitingForActive = false
        observer?.cancel()
        observer = nil
        disarm()
        current = nil
        output = nil
        closePicker()
        if let island {
            await updates?.value
            await island.end(nil, dismissalPolicy: .immediate)
        }
        island = nil
        islandStatus = "未启动"
        updates = nil
        islandNote = ""
        symbol = "–"
        message = detail
        phase = .idle
    }
}

extension Session: SCContentSharingPickerObserver, SCStreamDelegate {
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                         didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in await self.begin(filter) }
    }

    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker,
                                         didCancelFor stream: SCStream?) {
        Task { @MainActor in self.cancelChoice("已取消共享") }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in self.cancelChoice("无法打开系统共享面板") }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            if self.current === stream { await self.cleanUp("系统已中止共享") }
        }
    }
}
