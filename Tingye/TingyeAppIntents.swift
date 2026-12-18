import Foundation
import AppIntents

extension Notification.Name {
    static let tingyeContinueReading = Notification.Name("com.shatianrui.tingye.intent.continueReading")
    static let tingyeContinueListening = Notification.Name("com.shatianrui.tingye.intent.continueListening")
}

struct ContinueReadingIntent: AppIntent {
    static var title: LocalizedStringResource = "继续阅读"
    static var description = IntentDescription("打开听页并继续阅读最近一本书。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .tingyeContinueReading, object: nil)
        return .result()
    }
}

struct ContinueListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "继续听书"
    static var description = IntentDescription("打开听页并继续朗读最近一本书。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: .tingyeContinueListening, object: nil)
        return .result()
    }
}

struct TingyeAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ContinueReadingIntent(),
            phrases: [
                "用\(.applicationName)继续阅读",
                "在\(.applicationName)看书",
                "Continue reading in \(.applicationName)"
            ],
            shortTitle: "继续阅读",
            systemImageName: "book"
        )
        AppShortcut(
            intent: ContinueListeningIntent(),
            phrases: [
                "用\(.applicationName)继续听书",
                "在\(.applicationName)听书",
                "Continue listening in \(.applicationName)"
            ],
            shortTitle: "继续听书",
            systemImageName: "headphones"
        )
    }
}
