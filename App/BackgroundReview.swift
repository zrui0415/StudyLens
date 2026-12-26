import ActivityKit
import AppIntents
import Foundation

@MainActor
private enum ReviewGate {
    static var active = false
}

private enum BackgroundReviewError: LocalizedError {
    case disabled, unavailable, busy, authorization
    var errorDescription: String? {
        switch self {
        case .disabled: return "请先在拾题设置中允许快捷指令自学提交，并配置 AI 接口。"
        case .unavailable: return "请先在拾题内开启常驻灵动岛。未发送任何文字。"
        case .busy: return "正在处理上一份自学内容，请稍后再试。"
        case .authorization: return "系统未允许拾题使用实时活动，请在 iPhone 设置中开启。"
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
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw BackgroundReviewError.authorization }
        if current != nil { return }
        _ = try Activity.request(attributes: ReviewProgressAttributes(persistent: true),
                                 content: ActivityContent(state: .init(stage: .idle), staleDate: nil),
                                 pushType: nil)
    }

    static func clear() async {
        guard !ReviewGate.active, let activity = current else { return }
        await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
    }

    static func clearCompactIfNeeded() async {
        guard !ReviewGate.active, let activity = current else { return }
        if activity.content.state.compactFeedback {
            await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
        }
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
        for activity in Activity<ReviewProgressAttributes>.activities where activity.attributes.persistent == true {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    fileprivate static func prepareForRequest(_ activity: Activity<ReviewProgressAttributes>?, display: IslandDisplayBehavior) async {
        guard let activity else { return }
        switch display {
        case .hidden:
            if activity.content.state.stage != .idle || activity.content.state.answer != nil {
                await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
            }
        case .timed, .persistent:
            await activity.update(ActivityContent(state: .init(stage: .processing), staleDate: nil))
        }
    }

    fileprivate static func publishAnswer(_ answer: String, to activity: Activity<ReviewProgressAttributes>?,
                                          display: IslandDisplayBehavior, fontSize: Double) async {
        guard let activity, current?.id == activity.id else { return }
        switch display {
        case .hidden:
            if activity.content.state.stage != .idle || activity.content.state.answer != nil {
                await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
            }
        case .timed(let seconds):
            await activity.update(ActivityContent(
                state: .init(stage: .finished, answer: answer, compactFeedback: true, answerFontSize: fontSize),
                staleDate: Date().addingTimeInterval(Double(seconds))
            ))
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            if current?.id == activity.id {
                await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
            }
        case .persistent:
            await activity.update(ActivityContent(
                state: .init(stage: .finished, answer: answer, compactFeedback: false, answerFontSize: fontSize),
                staleDate: nil
            ))
        }
    }

    fileprivate static func markFailed(_ activity: Activity<ReviewProgressAttributes>?, display: IslandDisplayBehavior) async {
        guard display != .hidden, let activity, current?.id == activity.id else { return }
        await activity.update(ActivityContent(state: .init(stage: .failed), staleDate: nil))
    }
}

struct SubmitStudyText: LiveActivityIntent {
    static var title: LocalizedStringResource = "提交自学文本并显示反馈"
    static var description = IntentDescription("将提供的文本在本机筛选后直接提交已配置的 AI 服务；开启复习震动反馈时非简答题不在灵动岛显示答案，简答题仍按原方案显示。")
    static var openAppWhenRun = false

    @Parameter(title: "自学文字") var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !ReviewGate.active else { throw BackgroundReviewError.busy }
        ReviewGate.active = true
        defer { ReviewGate.active = false }

        let settings = AISettings.load()
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey: "backgroundReviewEnabled"), settings.enabled else {
            throw BackgroundReviewError.disabled
        }
        guard text.count <= 12000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw text.count > 12000 ? ImportError.large : ImportError.empty
        }
        let masks = prefs.string(forKey: "reviewBlockedTerms") ?? ""
        let question = try TextReview.preview(text, blocked: masks)
        let key = try Credentials.read(settings.keyID()) ?? ""
        let kind = TextReview.kind(raw: text, question: question)
        let tactileEnabled = prefs.bool(forKey: "studyTactileEnabled")
        let display = TextReview.islandDisplay(kind: kind, tactileEnabled: tactileEnabled)
        let activity = PersistentStudyActivity.current
        if display != .hidden && activity == nil {
            throw BackgroundReviewError.unavailable
        }
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind)

        await PersistentStudyActivity.prepareForRequest(activity, display: display)
        do {
            try Task.checkCancellation()
            let answer = try await TextReview.explain(request)
            try Task.checkCancellation()
            let short = TextReview.visibleFeedback(answer, kind: kind)
            if tactileEnabled {
                let duration = prefs.object(forKey: "studyTactileDuration") == nil ? 0.2 : prefs.double(forKey: "studyTactileDuration")
                let interval = prefs.object(forKey: "studyTactileInterval") == nil ? 0.5 : prefs.double(forKey: "studyTactileInterval")
                if let plan = StudyTactilePlan.make(answer: short, kind: kind, question: question, duration: duration, interval: interval) {
                    StudyTactileStore.prepare(plan)
                }
            }
            let font = min(22, max(9, prefs.double(forKey: "feedbackFontSize")))
            await PersistentStudyActivity.publishAnswer(short, to: activity, display: display, fontSize: font)
        } catch {
            await PersistentStudyActivity.markFailed(activity, display: display)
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

private enum DirectReviewError: LocalizedError {
    case disabled
    var errorDescription: String? {
        switch self {
        case .disabled: return "请先配置 AI 并开启快捷指令自学提交。"
        }
    }
}

private struct SelectedReviewFeedback: Codable { let answer: String; let waits: [Double] }

struct SubmitSelectedStudyReview: LiveActivityIntent {
    static var title: LocalizedStringResource = "直接提交自学文字并震动反馈"
    static var description = IntentDescription("对识别或选取的文字本机筛选后直接发送至已配置的 AI 服务；开启复习震动反馈时返回震动间隔并关闭非简答题的灵动岛显示，简答题仍按原方案在灵动岛显示。")
    static var openAppWhenRun = false
    @Parameter(title: "已选自学文字") var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard !ReviewGate.active else { throw BackgroundReviewError.busy }
        ReviewGate.active = true
        defer { ReviewGate.active = false }

        let settings = AISettings.load()
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey: "backgroundReviewEnabled"), settings.enabled else {
            throw DirectReviewError.disabled
        }
        guard text.count <= 12000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw text.count > 12000 ? ImportError.large : ImportError.empty
        }
        let question = try TextReview.preview(text, blocked: prefs.string(forKey: "reviewBlockedTerms") ?? "")
        let key = try Credentials.read(settings.keyID()) ?? ""
        let kind = TextReview.kind(raw: text, question: question)
        let tactileEnabled = prefs.bool(forKey: "studyTactileEnabled")
        let display = TextReview.islandDisplay(kind: kind, tactileEnabled: tactileEnabled)
        let activity = PersistentStudyActivity.current
        if display != .hidden && activity == nil {
            throw BackgroundReviewError.unavailable
        }
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind)

        await PersistentStudyActivity.prepareForRequest(activity, display: display)
        do {
            try Task.checkCancellation()
            let response = try await TextReview.explain(request)
            try Task.checkCancellation()
            let answer = TextReview.visibleFeedback(response, kind: kind)
            let plan: StudyTactilePlan?
            if tactileEnabled {
                let duration = prefs.object(forKey: "studyTactileDuration") == nil ? 0.2 : prefs.double(forKey: "studyTactileDuration")
                let interval = prefs.object(forKey: "studyTactileInterval") == nil ? 0.5 : prefs.double(forKey: "studyTactileInterval")
                plan = StudyTactilePlan.make(answer: answer, kind: kind, question: question, duration: duration, interval: interval)
            } else {
                plan = nil
            }
            let font = min(22, max(9, prefs.double(forKey: "feedbackFontSize")))
            await PersistentStudyActivity.publishAnswer(answer, to: activity, display: display, fontSize: font)
            let data = try JSONEncoder().encode(SelectedReviewFeedback(answer: answer, waits: plan?.shortcutWaits ?? []))
            return .result(value: String(decoding: data, as: UTF8.self))
        } catch {
            await PersistentStudyActivity.markFailed(activity, display: display)
            throw error
        }
    }
}
