import SwiftUI
import AppIntents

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
    @State private var blocked = ""
    @State private var preview = ""
    @State private var explanation = ""
    @State private var issue = ""
    @State private var showSettings = false
    @State private var confirmSend = false
    @State private var busy = false
    @State private var job: Task<Void, Never>?
    @State private var generation = UUID()
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            Form {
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
                    Button("本地筛选并预览") { makePreview() }
                        .disabled(inbox.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                } header: { Text("隐私过滤") } footer: { Text("每行一个屏蔽词，如姓名或学号。未通过完整性检查的文本不会提交。") }
                if !preview.isEmpty {
                    Section {
                        Text(preview).textSelection(.enabled).privacySensitive()
                        Button {
                            confirmSend = true
                        } label: {
                            if busy { ProgressView() }
                            else { Label("生成复习解析", systemImage: "book") }
                        }.disabled(busy)
                    } header: { Text("待发送内容") }
                      footer: { Text("仅此筛选结果会发给已配置的 AI 服务。") }
                }
                if !explanation.isEmpty {
                    Section("复习解析") { Text(explanation).textSelection(.enabled) }
                }
                if !issue.isEmpty { Section("提示") { Text(issue).foregroundStyle(.secondary) } }
                Section("设置") {
                    Button("AI 设置") { showSettings = true }.disabled(busy)
                    Text("当前服务：\(settings.displayName) · \(settings.model)").font(.caption)
                }
            }
            .navigationTitle("拾题 · 文本版")
            .toolbar { ToolbarItem(placement: .keyboard) { Button("完成") { editing = false } } }
            .sheet(isPresented: $showSettings) { AIOptions(settings: settings) { value in settings = value } }
            .onChange(of: inbox.text) { _, _ in invalidate() }
            .onChange(of: inbox.importID) { _, _ in invalidate() }
            .onChange(of: blocked) { _, _ in invalidate() }
            .confirmationDialog("确认发送已预览的学习资料？", isPresented: $confirmSend, titleVisibility: .visible) {
                Button("发送并生成解析") { review() }
                Button("取消", role: .cancel) { }
            } message: { Text("仅在允许的自学场景使用。发送文字可能产生费用。") }
        }
    }

    private func invalidate() {
        generation = UUID()
        job?.cancel()
        job = nil
        busy = false
        preview = ""
        explanation = ""
        issue = ""
    }
    private func makePreview() {
        invalidate()
        editing = false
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
            busy = true
            issue = ""
            explanation = ""
            job = Task { @MainActor in
                do {
                    let result = try await TextReview.explain(request)
                    guard !Task.isCancelled, generation == id else { return }
                    explanation = result
                } catch {
                    guard !Task.isCancelled, generation == id else { return }
                    issue = error.localizedDescription
                }
                if generation == id { busy = false }
            }
        } catch { issue = error.localizedDescription }
    }
}
