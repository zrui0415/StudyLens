import SwiftUI
import AppIntents
import ActivityKit

@MainActor
final class ReviewInbox: ObservableObject {
    static let shared = ReviewInbox()
    @Published var text = ""
    @Published var importID = UUID()
    func receive(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ImportError.empty }
        guard trimmed.count <= 12000 else { throw ImportError.large }
        text = trimmed
        importID = UUID()
    }
}

enum ImportError: LocalizedError {
    case empty, large
    var errorDescription: String? {
        switch self {
        case .empty: return "没有收到文字，请检查快捷指令的输出。"
        case .large: return "文本超过 12000 字，请选取一道题或一段学习资料。"
        }
    }
}

struct ImportReviewText: AppIntent {
    static var title: LocalizedStringResource = "导入复习文本"
    static var description = IntentDescription("把你主动选择、允许用于学习的文字导入拾题文本版，打开 App 预览；不会在后台录屏或发送。")
    static var openAppWhenRun = true

    @Parameter(title: "文字") var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        try ReviewInbox.shared.receive(text)
        return .result()
    }
}

@main
struct StudyLensTextApp: App {
    var body: some Scene {
        WindowGroup { ReviewHome() }
    }
}

struct ReviewHome: View {
    @StateObject private var inbox = ReviewInbox.shared
    @State private var settings = AISettings.load()
    @AppStorage("reviewBlockedTerms") private var blocked = ""
    @State private var preview = ""
    @State private var explanation = ""
    @AppStorage("studyTactileEnabled") private var tactileEnabled = false
    @AppStorage("studyTactileDuration") private var tactileDuration = 0.2
    @AppStorage("studyTactileInterval") private var tactileInterval = 0.5
    @AppStorage("studyTactileObjectiveIsland") private var tactileObjectiveIsland = true
    @StateObject private var tactilePlayer = StudyTactilePlayer()
    @State private var tactileStatus = ""
    private var tactilePlan: StudyTactilePlan? {
        guard tactileEnabled, !explanation.isEmpty else { return nil }
        return StudyTactilePlan.make(answer: explanation,
             kind: TextReview.kind(raw: inbox.text, question: preview),
             question: preview, duration: tactileDuration, interval: tactileInterval)
    }
    @State private var issue = ""
    @State private var showSettings = false
    @State private var showTutorial = false
    @AppStorage("reviewProgressEnabled") private var showProgress = false
    @AppStorage("feedbackFontSize") private var feedbackFontSize = 9.0
    @State private var progress: Activity<ReviewProgressAttributes>?
    @AppStorage("backgroundReviewEnabled") private var backgroundReviewEnabled = false
    @State private var askBackgroundPermission = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var persistentActive = false
    @State private var persistentActivityID: String?
    @State private var changingPersistentActivity = false
    @State private var persistentStatus = ""
    @State private var persistentError = false
    @State private var shortcutImportStatus = ""
    @State private var shortcutImportFailed = false
    @Environment(\.openURL) private var openURL
    @State private var busy = false
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("快捷指令") {
                    Button { showTutorial = true } label: {
                        Label("使用教程", systemImage: "book")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(action: addStudyShortcut) {
                        Label("添加实验版快捷指令", systemImage: "plus.circle")
                    }
                    if !shortcutImportStatus.isEmpty {
                        Text(shortcutImportStatus)
                            .font(.caption)
                            .foregroundStyle(shortcutImportFailed ? Color.red : Color.secondary)
                    }
                    Text("将打开苹果的快捷指令导入页面，确认后才会添加。请仅用于允许使用 AI 的自学内容。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("灵动岛") {
                    Toggle("常驻灵动岛", isOn: Binding(
                        get: { persistentActive },
                        set: { setPersistentActivity($0) }
                    ))
                    .disabled(changingPersistentActivity)
                    .sensoryFeedback(.selection, trigger: persistentActive)
                    HStack(spacing: 8) {
                        if changingPersistentActivity {
                            ProgressView()
                        } else {
                            Image(systemName: persistentError ? "exclamationmark.circle.fill" : (persistentActive ? "checkmark.circle.fill" : "circle"))
                                .foregroundStyle(persistentError ? Color.red : (persistentActive ? Color.green : Color.secondary))
                        }
                        Text(persistentStatus.isEmpty ? (persistentActive ? "已开启" : "已关闭") : persistentStatus)
                            .font(.caption)
                            .foregroundStyle(persistentError ? Color.red : Color.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Button("关闭自学反馈") {
                        Task { await PersistentStudyActivity.clear() }
                    }
                    .disabled(!persistentActive || changingPersistentActivity)
                }
                Section {
                    Text("无需屏幕共享。导入你有许可的文字后，在本机检查题目。请在课后或允许使用 AI 的自学场景中使用。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    TextEditor(text: $inbox.text)
                        .frame(minHeight: 160)
                        .focused($editing)
                        .privacySensitive()
                        .accessibilityLabel("待复习文字")
                    HStack {
                        Button("使用内置样题") { inbox.text = AnswerService.probe }
                        Spacer()
                        Button("清空", role: .destructive) { inbox.text = ""; invalidate(); editing = false }
                            .disabled(inbox.text.isEmpty)
                    }
                } header: { Text("导入文字") }
                Section {
                    TextEditor(text: $blocked)
                        .frame(minHeight: 70)
                        .privacySensitive()
                        .accessibilityLabel("屏蔽词")
                    Text("导入或编辑文字后自动在本机筛选。").font(.caption)
                } header: { Text("隐私过滤") } footer: { Text("每行一个屏蔽词，如姓名或学号。未通过完整性检查的文本不会提交。") }
                if !preview.isEmpty {
                    Section {
                        Text(preview).textSelection(.enabled).privacySensitive()
                        Button {
                            review()
                        } label: {
                            if busy { ProgressView() }
                            else { Label("确认发送并获取精简答案", systemImage: "book") }
                        }.disabled(busy)
                    } header: { Text("待发送内容") }
                      footer: { Text("点击确认即将此筛选结果发送至所选 AI 服务，可能产生费用。仅在允许使用 AI 的自学中使用。") }
                }
                if !explanation.isEmpty {
                    Section("精简复习答案") {
                        Text(explanation).textSelection(.enabled)
                        if let plan = tactilePlan {
                            Button("播放震动反馈") {
                                do { try tactilePlayer.play(plan); tactileStatus = "正在播放已显示的复习结果。" }
                                catch { tactileStatus = error.localizedDescription }
                            }
                            Button("准备快捷指令震动反馈") {
                                StudyTactileStore.prepare(plan)
                                tactileStatus = "已准备。两分钟内运行实验版的复习震动快捷指令。"
                            }
                        }
                    }
                }
                if !issue.isEmpty { Section("提示") { Text(issue).foregroundStyle(.secondary) } }
                Section("震动反馈 · 实验功能") {
                    Toggle("启用复习震动反馈", isOn: $tactileEnabled)
                    if tactileEnabled {
                        Toggle("选择、判断题显示在灵动岛", isOn: $tactileObjectiveIsland)
                        Text(tactileObjectiveIsland ? "客观题在灵动岛显示复习结果，然后震动。" : "客观题改在快捷指令的可见结果确认窗口显示；确认后播放震动。大题仍在灵动岛显示。")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("App 内单次震动：\(tactileDuration, specifier: "%.2f") 秒")
                        Slider(value: $tactileDuration, in: 0.05...0.8, step: 0.05)
                        Text("震动间隔：\(tactileInterval, specifier: "%.1f") 秒")
                        Slider(value: $tactileInterval, in: 0.1...2.0, step: 0.1)
                        Button("试震 3 次") {
                            let test = StudyTactilePlan(groups: [3], interval: tactileInterval,
                                groupGap: max(1.5, tactileInterval * 3), duration: tactileDuration)
                            do { try tactilePlayer.play(test); tactileStatus = "正在测试 App 内震动。" }
                            catch { tactileStatus = error.localizedDescription }
                        }
                        Button("恢复默认震动设置") { tactileDuration = 0.2; tactileInterval = 0.5 }
                        Text("App 内支持时长和间隔；快捷指令执行系统震动，时长由 iOS 控制。可主动确认提交已选自学文字，直接播放可见复习结果。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !tactileStatus.isEmpty { Text(tactileStatus).font(.caption).foregroundStyle(.secondary) }
                }
                Section("设置") {
                    Toggle("灵动岛显示复习进度", isOn: $showProgress).disabled(busy)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("展开答案字号：\(Int(feedbackFontSize)) pt")
                        Slider(value: $feedbackFontSize, in: 9...22, step: 1)
                            .accessibilityLabel("展开答案字号")
                        Text("字号预览：温度改变会影响电阻。")
                            .font(.system(size: feedbackFontSize, weight: .semibold))
                            .padding(8)
                        Button("恢复默认字号") { feedbackFontSize = 9 }
                    }
                    Button("AI 设置") { showSettings = true }.disabled(busy)
                    Text("当前服务：\(settings.displayName) · \(settings.model)").font(.caption)
                }
                Section {
                    Toggle("允许快捷指令主动提交自学文本", isOn: Binding(get: { backgroundReviewEnabled }, set: { value in
                        if value { askBackgroundPermission = true } else { backgroundReviewEnabled = false }
                    })).disabled(!settings.enabled || busy)
                } header: { Text("快捷指令自学模式") }
                footer: { Text("默认关闭。先打开首页的常驻灵动岛开关。授权后，仅在你主动执行「提交自学文本并显示反馈」时发送本机筛选后的文字。你可以随时关闭。反馈显示在灵动岛，可能被旁人看到。仅限有许可的学习资料，不用于限制 AI 辅助的练习。") }
            }
            .navigationTitle("拾题")
            .toolbar { ToolbarItem(placement: .keyboard) { Button("完成") { editing = false } } }
            .sheet(isPresented: $showTutorial) { StudyGuideView() }
            .sheet(isPresented: $showSettings) { AIOptions(settings: settings) { value in
                if settings != value { backgroundReviewEnabled = false }
                settings = value
            } }
            .confirmationDialog("允许快捷指令提交自学文本？", isPresented: $askBackgroundPermission, titleVisibility: .visible) {
                Button("允许主动提交") { backgroundReviewEnabled = true }
                Button("取消", role: .cancel) { backgroundReviewEnabled = false }
            } message: { Text("每次主动运行指定快捷指令时，会将本地筛选的文字发送给所选 AI 服务，可能产生费用。请确保内容与场景允许外部辅助。只有你本人可以开启或关闭。") }
            .onAppear { makePreview(); refreshPersistentActivity() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshPersistentActivity() }
            }
            .task(id: persistentActivityID) {
                guard let activity = PersistentStudyActivity.current,
                      activity.id == persistentActivityID else { return }
                for await state in activity.activityStateUpdates {
                    if Task.isCancelled { return }
                    if state == .ended || state == .dismissed {
                        if persistentActivityID == activity.id {
                            refreshPersistentActivity()
                        }
                        return
                    }
                }
            }
            .onChange(of: inbox.text) { _, _ in makePreview() }
            .onChange(of: inbox.importID) { _, _ in makePreview() }
            .onChange(of: blocked) { _, _ in makePreview() }
            .onChange(of: feedbackFontSize) { _, value in Task { await PersistentStudyActivity.applyFontSize(value) } }
            .onChange(of: tactileEnabled) { _, enabled in if !enabled { StudyTactileStore.clear() } }
        }
    }

    @MainActor
    private func addStudyShortcut() {
        guard let link = Bundle.main.object(forInfoDictionaryKey: "StudyShortcutShareURL") as? String,
              let components = URLComponents(string: link),
              components.scheme == "https",
              components.host == "www.icloud.com",
              components.user == nil, components.password == nil,
              components.port == nil, components.query == nil, components.fragment == nil,
              components.path.range(of: #"^/shortcuts/[A-Za-z0-9]+$"#, options: .regularExpression) != nil,
              let url = components.url else {
            shortcutImportFailed = true
            shortcutImportStatus = "实验指令需先在快捷指令中导入并验证，正式版指令不受影响。"
            return
        }
        shortcutImportFailed = false
        shortcutImportStatus = "请在快捷指令页面核对内容并确认添加。"
        openURL(url) { accepted in
            Task { @MainActor in
                if !accepted {
                    shortcutImportFailed = true
                    shortcutImportStatus = "未能打开导入链接，请检查网络或快捷指令 App。"
                }
            }
        }
    }

    @MainActor
    private func refreshPersistentActivity() {
        let activity = PersistentStudyActivity.current
        let wasActive = persistentActive
        persistentActive = activity != nil
        persistentActivityID = activity?.id
        if !changingPersistentActivity && wasActive != persistentActive {
            persistentStatus = persistentActive ? "已开启" : "常驻活动已结束"
            persistentError = false
        }
    }

    @MainActor
    private func setPersistentActivity(_ enabled: Bool) {
        guard !changingPersistentActivity else { return }
        changingPersistentActivity = true
        persistentError = false
        persistentStatus = enabled ? "正在开启…" : "正在关闭…"
        Task { @MainActor in
            defer { changingPersistentActivity = false }
            do {
                if enabled { try PersistentStudyActivity.start() }
                else { await PersistentStudyActivity.stop() }
                refreshPersistentActivity()
                if persistentActive == enabled {
                    persistentStatus = enabled ? "已开启 · 可以运行快捷指令" : "已关闭"
                } else {
                    persistentStatus = enabled ? "未能开启，请检查实时活动权限。" : "未能关闭，请重试。"
                    persistentError = true
                }
            } catch {
                refreshPersistentActivity()
                persistentError = true
                persistentStatus = error.localizedDescription
            }
        }
    }

    private func invalidate() {
        StudyTactileStore.clear()
        tactileStatus = ""
        generation = UUID()
        job?.cancel()
        job = nil
        if let old = progress {
            progress = nil
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        busy = false
        preview = ""
        explanation = ""
        issue = ""
    }
    private func makePreview() {
        invalidate()
        guard !inbox.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            preview = try TextReview.preview(inbox.text, blocked: blocked)
        } catch { issue = error.localizedDescription }
    }
    private func review() {
        guard !preview.isEmpty, !busy else { return }
        guard settings.enabled else { issue = "请先在 AI 设置中允许手动提交并保存。"; return }
        do {
            let checked = try TextReview.preview(inbox.text, blocked: blocked)
            guard checked == preview else { invalidate(); issue = "文本已改变，请重新预览。"; return }
            let key = try Credentials.read(settings.keyID()) ?? ""
            let kind = TextReview.kind(raw: inbox.text, question: checked)
            let request = try TextReview.request(settings: settings, key: key, question: checked, kind: kind)
            let id = UUID()
            generation = id
            editing = false
            busy = true
            if showProgress && ActivityAuthorizationInfo().areActivitiesEnabled {
                progress = try? Activity.request(attributes: ReviewProgressAttributes(),
                    content: ActivityContent(state: .init(stage: .processing), staleDate: Date().addingTimeInterval(60)), pushType: nil)
            }
            issue = ""
            explanation = ""
            job = Task { @MainActor in
                do {
                    let result = try await TextReview.explain(request)
                    guard !Task.isCancelled, generation == id else { return }
                    explanation = TextReview.visibleFeedback(result, kind: kind)
                    if let finished = progress {
                        progress = nil
                        await finished.end(ActivityContent(state: .init(stage: .finished), staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(15)))
                    }
                } catch {
                    guard !Task.isCancelled, generation == id else { return }
                    issue = error.localizedDescription
                    if let failed = progress {
                        progress = nil
                        await failed.end(ActivityContent(state: .init(stage: .failed), staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(10)))
                    }
                }
                if generation == id { busy = false }
            }
        } catch { issue = error.localizedDescription }
    }
}
