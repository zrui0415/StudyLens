import AppIntents
import Combine
import CoreHaptics
import Foundation

@MainActor
final class StudyTactilePlayer: ObservableObject {
    private var engine: CHHapticEngine?
    private var player: (any CHHapticPatternPlayer)?

    func play(_ plan: StudyTactilePlan) throws {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            throw TactileError.unsupported
        }
        if engine == nil {
            engine = try CHHapticEngine()
            engine?.isAutoShutdownEnabled = true
        }
        guard let engine else { throw TactileError.unsupported }
        try? player?.stop(atTime: CHHapticTimeImmediate)
        try engine.start()
        let parameters = [CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)]
        let events = plan.events.map {
            CHHapticEvent(eventType: .hapticContinuous, parameters: parameters,
                          relativeTime: $0, duration: plan.duration)
        }
        player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
        try player?.start(atTime: CHHapticTimeImmediate)
    }
}
enum TactileError: LocalizedError {
    case unsupported, noApprovedReview
    var errorDescription: String? {
        switch self {
        case .unsupported: return "设备不支持可调节震动，请使用快捷指令的系统震动测试。"
        case .noApprovedReview: return "请先在拾题实验版中完成并查看允许 AI 辅助的自学复习，再点击准备快捷指令震动反馈。"
        }
    }
}

// No question input, screen access or AI network calls. Only replay an explicit
// user-approved, recently displayed review result; the payload contains counts.
struct GetApprovedStudyTactilePlan: AppIntent {
    static var title: LocalizedStringResource = "获取已确认的复习震动反馈"
    static var description = IntentDescription("获取已在 App 内展示并主动确认的近期复习震动计划。不会读取其他 App 或提交文字。")
    static var openAppWhenRun = false
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard UserDefaults.standard.bool(forKey: "studyTactileEnabled"),
              let plan = StudyTactileStore.take() else { throw TactileError.noApprovedReview }
        let data = try JSONEncoder().encode(["waits": plan.shortcutWaits])
        return .result(value: String(decoding: data, as: UTF8.self))
    }
}
