import Foundation
import AppIntents

struct ReadOnce: LiveActivityIntent {
    static var title: LocalizedStringResource = "识别一次练习文字"
    static var description = IntentDescription("先在拾题中开启屏幕共享。若已启用自动答题，将向所选 AI 服务发送筛选后的文字。")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        guard Session.shared.isRunning else { throw LensError.inactive }
        Session.shared.read()
        return .result()
    }
}

struct StopSharing: LiveActivityIntent {
    static var title: LocalizedStringResource = "结束拾题共享"
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await Session.shared.stop()
        return .result()
    }
}

enum LensError: LocalizedError {
    case inactive
    var errorDescription: String? { "请在拾题中开启屏幕共享后重试。" }
}

struct LensShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ReadOnce(), phrases: ["用\(.applicationName)识别一次"],
                    shortTitle: "识别一次练习文字", systemImageName: "text.viewfinder")
        AppShortcut(intent: StopSharing(), phrases: ["结束\(.applicationName)共享"],
                    shortTitle: "结束拾题共享", systemImageName: "stop.circle")
    }
}
