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
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind)

        await activity.update(ActivityContent(state: .init(stage: .processing), staleDate: nil))
        do {
            try Task.checkCancellation()
            let answer = try await TextReview.explain(request)
            try Task.checkCancellation()
            guard PersistentStudyActivity.current?.id == activity.id else { return .result() }
            let short = TextReview.visibleFeedback(answer, kind: kind)
            let font = min(22, max(9, UserDefaults.standard.double(forKey: "feedbackFontSize")))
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


private enum DirectReviewError: LocalizedError {
    case disabled, restricted
    var errorDescription: String? {
        switch self {
        case .disabled: return "请先在实验版配置 AI、开启快捷指令自学授权和震动反馈。"
        case .restricted: return "此内容可能来自受限评估。请使用课后复习或允许 AI 辅助的学习资料。"
        }
    }
}

private struct SelectedReviewFeedback: Codable { let answer: String; let waits: [Double] }

struct SubmitSelectedStudyReview: LiveActivityIntent {
    static var title: LocalizedStringResource = "提交已选自学文字并震动反馈"
    static var description = IntentDescription("主动选择并确认允许 AI 辅助的自学文字，返回可见复习答案及系统震动间隔。不会读取屏幕、不用于受限考试。")
    static var openAppWhenRun = false
    @Parameter(title: "已选自学文字") var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard !ReviewGate.active else { throw BackgroundReviewError.busy }
        ReviewGate.active = true
        defer { ReviewGate.active = false }
        let settings = AISettings.load()
        let prefs = UserDefaults.standard
        guard prefs.bool(forKey: "backgroundReviewEnabled"), prefs.bool(forKey: "studyTactileEnabled"), settings.enabled else {
            throw DirectReviewError.disabled
        }
        guard SelectedStudyReviewGuard.permits(text) else { throw DirectReviewError.restricted }
        guard text.count <= 12000, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw text.count > 12000 ? ImportError.large : ImportError.empty
        }
        guard let activity = PersistentStudyActivity.current else { throw BackgroundReviewError.unavailable }
        let question = try TextReview.preview(text, blocked: prefs.string(forKey: "reviewBlockedTerms") ?? "")
        try await requestConfirmation(actionName: .continue, dialog: IntentDialog("请确认以下文字是允许 AI 辅助的自学或课后复习内容，并同意发送至所选 AI 服务：\n\(question)"))
        // Check authorization again after the operating system's visible prompt.
        guard prefs.bool(forKey: "backgroundReviewEnabled"), prefs.bool(forKey: "studyTactileEnabled"),
              AISettings.load() == settings, PersistentStudyActivity.current?.id == activity.id else {
            throw DirectReviewError.disabled
        }
        let key = try Credentials.read(settings.keyID()) ?? ""
        let kind = TextReview.kind(raw: text, question: question)
        let request = try TextReview.request(settings: settings, key: key, question: question, kind: kind)
        await activity.update(ActivityContent(state: .init(stage: .processing), staleDate: nil))
        do {
            try Task.checkCancellation()
            let response = try await TextReview.explain(request)
            try Task.checkCancellation()
            guard PersistentStudyActivity.current?.id == activity.id else { throw BackgroundReviewError.unavailable }
            let answer = TextReview.visibleFeedback(response, kind: kind)
            let duration = prefs.object(forKey: "studyTactileDuration") == nil ? 0.2 : prefs.double(forKey: "studyTactileDuration")
            let interval = prefs.object(forKey: "studyTactileInterval") == nil ? 0.5 : prefs.double(forKey: "studyTactileInterval")
            let plan = StudyTactilePlan.make(answer: answer, kind: kind, question: question, duration: duration, interval: interval)
            let font = min(22, max(9, prefs.double(forKey: "feedbackFontSize")))
            let islandPreference = prefs.object(forKey: "studyTactileObjectiveIsland") == nil || prefs.bool(forKey: "studyTactileObjectiveIsland")
            if SelectedStudyReviewPresentation.showsIsland(kind, objectivePreference: islandPreference) {
                // Keep a visible result on the existing Live Activity. Extended responses retain the prior text display.
                await activity.update(ActivityContent(state: .init(stage: .finished, answer: answer, compactFeedback: kind != .extended, answerFontSize: font), staleDate: nil))
            } else {
                // Alternative visible review interface; never emit a concealed answer.
                await activity.update(ActivityContent(state: .init(stage: .idle), staleDate: nil))
                try await requestConfirmation(actionName: .continue, dialog: IntentDialog("复习答案：\(answer)\n确认查看结果并播放震动反馈。"))
                try Task.checkCancellation()
                guard prefs.bool(forKey: "backgroundReviewEnabled"), prefs.bool(forKey: "studyTactileEnabled"),
                      PersistentStudyActivity.current?.id == activity.id else { throw DirectReviewError.disabled }
            }
            let data = try JSONEncoder().encode(SelectedReviewFeedback(answer: answer, waits: plan?.shortcutWaits ?? []))
            return .result(value: String(decoding: data, as: UTF8.self), dialog: IntentDialog("复习答案：\(answer)"))
        } catch {
            if PersistentStudyActivity.current?.id == activity.id { await activity.update(ActivityContent(state: .init(stage: .failed), staleDate: nil)) }
            throw error
        }
    }
}
