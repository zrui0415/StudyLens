import ActivityKit
import Combine
import CoreMedia
import Foundation
import ScreenCaptureKit

@MainActor
final class Session: NSObject, ObservableObject {
    static let shared = Session()
    enum Phase { case idle, choosing, connecting, ready, reading, stopping }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message = "等待开启共享"
    @Published private(set) var recognized = ""
    @Published private(set) var islandNote = ""
    @Published private(set) var symbol = "–"
    var isRunning: Bool { phase == .ready || phase == .reading }

    private var current: SCStream?
    private var output: FrameReader?
    private var token: UUID?
    private var island: Activity<SessionAttributes>?
    private var resetTask: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var updates: Task<Void, Never>?

    func choose() {
        guard phase == .idle else { return }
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
        config.minimumFrameInterval = CMTime(value: 1, timescale: 4)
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
        startIsland()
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
        phase = .reading
        publish("…", "正在识别")
        output.arm(id)
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
            guard let self, self.token == id else { return }
            self.output?.arm(nil)
            self.token = nil
            self.phase = .ready
            self.flash("?", "未及时取得结果，请检查共享状态并重试")
        }
    }

    private func finish(_ id: UUID, _ result: String?) {
        guard phase == .reading, token == id else { return }
        timeout?.cancel()
        token = nil
        phase = .ready
        guard let text = result else { flash("!", "文字识别失败"); return }
        guard !text.isEmpty else { flash("0", "未读到可用文字"); return }
        recognized = text
        if Practice.matches(text) {
            flash("B", "内置样题匹配成功")
        } else {
            flash("✓", "已读到 \(text.count) 个字符，可在拾题内核对")
        }
    }

    private func startIsland() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            islandNote = "实时活动未开启，可在系统设置中允许拾题显示实时活动。"
            return
        }
        do {
            let state = SessionAttributes.ContentState(symbol: "–", message: message)
            island = try Activity.request(attributes: SessionAttributes(),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)),
                pushType: nil)
        } catch {
            islandNote = "实时活动未能启动，仍可在拾题内查看结果。"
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
        resetTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 6_000_000_000) } catch { return }
            guard let self, self.phase == .ready else { return }
            self.publish("–", "共享中，等待识别")
        }
    }

    func stop() async {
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
        output?.arm(nil)
        resetTask?.cancel()
        timeout?.cancel()
        expiry?.cancel()
        recognized = ""
    }

    private func cleanUp(_ detail: String) async {
        phase = .stopping
        disarm()
        current = nil
        output = nil
        closePicker()
        if let island {
            await updates?.value
            await island.end(nil, dismissalPolicy: .immediate)
        }
        island = nil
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
