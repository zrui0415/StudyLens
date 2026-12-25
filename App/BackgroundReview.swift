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
        case .unavailable: return "请先在拾题内开启常驻灵动岛。未发送任何文字。"
        case .busy: return "正在处理上一份自学内容，请稍后再试。"
        }
    }
}

@MainActor
enum PersistentStudyActivity {
    static var current: Activity<ReviewProgressAttributes>? {
        Activity<ReviewProgressAttributes>.activities.first {
            $0.attributes.persistent == true && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    static func start() throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw BackgroundReviewError.unavailable }
        if current != nil { return }
        _ = try Activity.request(attributes: ReviewProgressAttributes(persistent: true),
                                 content: ActivityContent(state: .init(stage: .idle), staleDate: nil),
                                 pushType: nil)
    }

    static func clear() async {
        guard !ReviewGate.active, let activity = current else { return }
        await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
    }

    static func applyFontSize(_ value: Double) async {
        guard let activity = current else { return }
        let content = activity.content
        guard content.state.stage == .finished, content.state.answer != nil else { return }
        var state = content.state
        state.answerFontSize = min(22, max(9, value))
        await activity.update(ActivityContent(state: state, staleDate: content.staleDate))
    }

    static func stop() async {
        for activity in Activity<ReviewProgressAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

struct SubmitStudyText: LiveActivityIntent {
    static var title: LocalizedStringResource = "提交自学文本并显示反馈"
    static var description = IntentDescription("将你主动提供且允许用于 AI 自学的文本在本机筛选，再提交已配置的 AI 服务；更新已经开启的自学实时活动。")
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
        // Never open a new Live Activity from the background submission.
        guard let activity = PersistentStudyActivity.current else { throw BackgroundReviewError.unavailable }
        guard text.count <= 12000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw text.count > 12000 ? ImportError.large : ImportError.empty
        }
        let masks = UserDefaults.standard.string(forKey: "reviewBlockedTerms") ?? ""
        let question = try TextReview.preview(text, blocked: masks)
        let key = try Credentials.read(settings.keyID()) ?? ""
        let kind = TextReview.kind(raw: text, question: question)
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind, fullReview: kind == .extended)

        await activity.update(ActivityContent(state: .init(stage: .processing), staleDate: nil))
        do {
            try Task.checkCancellation()
            let answer = try await TextReview.explain(request)
            try Task.checkCancellation()
            guard PersistentStudyActivity.current?.id == activity.id else { return .result() }
            let font = min(22, max(9, UserDefaults.standard.double(forKey: "feedbackFontSize")))
            let short: String
            let full: String
            if kind == .extended {
                let result = try TextReview.studyAnswer(answer, font: font)
                full = result.full
                short = result.summary
            } else {
                short = TextReview.visibleFeedback(answer, kind: kind)
                full = kind == .judgment ? short : answer
            }
            try LatestReviewStore.save(full)
            if let seconds = kind.displaySeconds {
                await activity.update(ActivityContent(state: .init(stage: .finished, answer: short, compactFeedback: true, answerFontSize: font),
                                                   staleDate: Date().addingTimeInterval(Double(seconds))))
                try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                if PersistentStudyActivity.current?.id == activity.id {
                    await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
                }
            } else {
                await activity.update(ActivityContent(state: .init(stage: .finished, answer: short, answerFontSize: font), staleDate: nil))
            }
        } catch {
            if PersistentStudyActivity.current?.id == activity.id {
                await activity.update(ActivityContent(state: .init(stage: .failed), staleDate: nil))
            }
            throw error
        }
        return .result()
    }
}

struct EndStudyFeedback: LiveActivityIntent {
    static var title: LocalizedStringResource = "关闭自学反馈"
    static var description = IntentDescription("清除拾题的自学反馈，保留已开启的常驻实时活动。")
    static var openAppWhenRun = false
    @MainActor
    func perform() async throws -> some IntentResult {
        guard !ReviewGate.active else { throw BackgroundReviewError.busy }
        await PersistentStudyActivity.clear()
        return .result()
    }
}

struct EndStudySession: LiveActivityIntent {
    static var title: LocalizedStringResource = "结束常驻灵动岛"
    static var description = IntentDescription("结束拾题常驻活动；可重新在 App 内开启。")
    static var openAppWhenRun = false
    @MainActor
    func perform() async throws -> some IntentResult {
        await PersistentStudyActivity.stop()
        return .result()
    }
}
