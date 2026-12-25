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
    @State private var issue = ""
    @State private var showSettings = false
    @State private var showLatest = false
    @State private var latestFull = ""
    @AppStorage("reviewProgressEnabled") private var showProgress = false
    @AppStorage("feedbackFontSize") private var feedbackFontSize = 9.0
    @State private var progress: Activity<ReviewProgressAttributes>?
    @AppStorage("backgroundReviewEnabled") private var backgroundReviewEnabled = false
    @State private var askBackgroundPermission = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var persistentActive = false
    @State private var busy = false
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showCompleteAnswer()
                    } label: {
                        Label("查看最近完整答案", systemImage: "doc.text")
                    }
                } footer: { Text("仅保留最近一次生成的完整答复，不保存原始题目或历史。可手动清空。") }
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
                    Section("精简复习答案") { Text(explanation).textSelection(.enabled) }
                }
                if !issue.isEmpty { Section("提示") { Text(issue).foregroundStyle(.secondary) } }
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
                    Text(persistentActive ? "常驻状态：已开启" : "常驻状态：未开启").font(.caption)
                    Button("开启常驻灵动岛") {
                        do { try PersistentStudyActivity.start(); persistentActive = PersistentStudyActivity.current != nil; issue = "常驻灵动岛已开启。之后快捷指令只更新现有活动。" }
                        catch { issue = error.localizedDescription }
                    }
                    Button("关闭自学反馈") { Task { await PersistentStudyActivity.clear() } }
                    Button("结束常驻灵动岛") { Task { await PersistentStudyActivity.stop(); persistentActive = false } }
                    Button("AI 设置") { showSettings = true }.disabled(busy)
                    Text("当前服务：\(settings.displayName) · \(settings.model)").font(.caption)
                }
                Section {
                    Toggle("允许快捷指令主动提交自学文本", isOn: Binding(get: { backgroundReviewEnabled }, set: { value in
                        if value { askBackgroundPermission = true } else { backgroundReviewEnabled = false }
                    })).disabled(!settings.enabled || busy)
                } header: { Text("快捷指令自学模式") }
                footer: { Text("默认关闭。先在本页开启常驻灵动岛。授权后，仅在你主动执行「提交自学文本并显示反馈」时发送本机筛选后的文字。你可以随时关闭。反馈显示在灵动岛，可能被旁人看到。仅限有许可的学习资料，不用于限制 AI 辅助的练习。") }
            }
            .navigationTitle("拾题")
            .toolbar { ToolbarItem(placement: .keyboard) { Button("完成") { editing = false } } }
            .sheet(isPresented: $showSettings) { AIOptions(settings: settings) { value in
                if settings != value { backgroundReviewEnabled = false }
                settings = value
            } }
            .sheet(isPresented: $showLatest) {
                NavigationStack {
                    ScrollView {
                        Text(latestFull.isEmpty ? "暂无完整答复" : latestFull)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled).padding().privacySensitive()
                    }
                    .navigationTitle("最近完整答案")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("清空", role: .destructive) {
                                do { try LatestReviewStore.clear(); latestFull = "" }
                                catch { issue = error.localizedDescription }
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { showLatest = false } }
                    }
                }
            }
            .onOpenURL { url in
                if url.scheme == "studylensreview" && url.host == "latest" { showCompleteAnswer() }
            }
            .confirmationDialog("允许快捷指令提交自学文本？", isPresented: $askBackgroundPermission, titleVisibility: .visible) {
                Button("允许主动提交") { backgroundReviewEnabled = true }
                Button("取消", role: .cancel) { backgroundReviewEnabled = false }
            } message: { Text("每次主动运行指定快捷指令时，会将本地筛选的文字发送给所选 AI 服务，可能产生费用。请确保内容与场景允许外部辅助。只有你本人可以开启或关闭。") }
            .onAppear { makePreview(); persistentActive = PersistentStudyActivity.current != nil }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { persistentActive = PersistentStudyActivity.current != nil }
            }
            .onChange(of: inbox.text) { _, _ in makePreview() }
            .onChange(of: inbox.importID) { _, _ in makePreview() }
            .onChange(of: blocked) { _, _ in makePreview() }
            .onChange(of: feedbackFontSize) { _, value in Task { await PersistentStudyActivity.applyFontSize(value) } }
        }
    }

    private func showCompleteAnswer() {
        do { latestFull = try LatestReviewStore.load(); showLatest = true }
        catch { issue = error.localizedDescription }
    }

    private func invalidate() {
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
            let request = try TextReview.request(settings: settings, key: key, question: checked)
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
                    try LatestReviewStore.save(result)
                    explanation = result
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
