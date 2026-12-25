import ActivityKit
import AppIntents
import Foundation

@MainActor
private enum ReviewGate {
    static var active = false
}

private enum BackgroundReviewError: LocalizedError {
    case disabled, unavailable, busy
    var errorDescription: String? {
        switch self {
        case .disabled: return "请先在拾题设置中允许快捷指令自学提交，并配置 AI 接口。"
        case .unavailable: return "实时活动不能启动，请检查系统权限和签名扩展。未发送任何文字。"
        case .busy: return "正在处理上一份自学内容，请稍后再试。"
        }
    }
}

struct SubmitStudyText: LiveActivityIntent {
    static var title: LocalizedStringResource = "提交自学文本并显示反馈"
    static var description = IntentDescription("将你主动提供且允许用于 AI 自学的文本在本机筛选，再提交已配置的 AI 服务；显示明确标注的复习反馈。无需录屏。")
    static var openAppWhenRun = false

    @Parameter(title: "自学文字") var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !ReviewGate.active else { throw BackgroundReviewError.busy }
        ReviewGate.active = true
        defer { ReviewGate.active = false }

        let settings = AISettings.load()
        guard UserDefaults.standard.bool(forKey: "backgroundReviewEnabled"), settings.enabled else {
            throw BackgroundReviewError.disabled
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw BackgroundReviewError.unavailable }
        guard text.count <= 12000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw text.count > 12000 ? ImportError.large : ImportError.empty
        }
        let masks = UserDefaults.standard.string(forKey: "reviewBlockedTerms") ?? ""
        let question = try TextReview.preview(text, blocked: masks)
        let key = try Credentials.read(settings.keyID()) ?? ""
        let kind = TextReview.kind(raw: text, question: question)
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind)

        for previous in Activity<ReviewProgressAttributes>.activities {
            await previous.end(nil, dismissalPolicy: .immediate)
        }

        let activity: Activity<ReviewProgressAttributes>
        do {
            activity = try Activity.request(attributes: ReviewProgressAttributes(),
                content: ActivityContent(state: .init(stage: .processing), staleDate: Date().addingTimeInterval(50)),
                pushType: nil)
        } catch { throw BackgroundReviewError.unavailable }
        do {
            try Task.checkCancellation()
            let answer = try await TextReview.explain(request)
            try Task.checkCancellation()
            // Do not leak raw input, keys or long responses into the system activity.
            let short = TextReview.visibleFeedback(answer, kind: kind)
            if let seconds = kind.displaySeconds {
                await activity.update(ActivityContent(state: .init(stage: .finished, answer: short, compactFeedback: true),
                    staleDate: Date().addingTimeInterval(Double(seconds))))
                try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                await activity.end(nil, dismissalPolicy: .immediate)
            } else {
                await activity.update(ActivityContent(state: .init(stage: .finished, answer: short), staleDate: nil))
                // No app-imposed timeout for longer study feedback. The user or
                // the next review may close it, and iOS still manages its lifetime.
            }
        } catch {
            await activity.update(ActivityContent(state: .init(stage: .failed), staleDate: Date().addingTimeInterval(8)))
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await activity.end(nil, dismissalPolicy: .immediate)
            throw error
        }
        return .result()
    }
}

struct EndStudyFeedback: LiveActivityIntent {
    static var title: LocalizedStringResource = "关闭自学反馈"
    static var description = IntentDescription("结束拾题的全部自学实时活动。")
    static var openAppWhenRun = false
    @MainActor
    func perform() async throws -> some IntentResult {
        for activity in Activity<ReviewProgressAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}