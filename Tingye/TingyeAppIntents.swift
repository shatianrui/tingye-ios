import Foundation
import AppIntents

extension Notification.Name {
    static let tingyePendingIntent = Notification.Name("com.shatianrui.tingye.intent.pending")
}

enum TingyeIntentAction: Sendable, Equatable {
    case continueReading
    case continueListening
    case openBook(String)
}

/// 缓存来自 Siri / 快捷指令的待执行动作，避免冷启动或应用锁未解锁时丢失通知。
@MainActor
enum TingyeIntentRouter {
    private(set) static var pending: TingyeIntentAction?

    static func dispatch(_ action: TingyeIntentAction, center: NotificationCenter = .default) {
        pending = action
        center.post(name: .tingyePendingIntent, object: nil)
    }

    static func takePending() -> TingyeIntentAction? {
        defer { pending = nil }
        return pending
    }
}

struct ContinueReadingIntent: AppIntent {
    static var title: LocalizedStringResource = "继续阅读"
    static var description = IntentDescription("打开听页并继续阅读最近一本书。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        TingyeIntentRouter.dispatch(.continueReading)
        return .result()
    }
}

struct ContinueListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "继续听书"
    static var description = IntentDescription("打开听页并继续朗读最近一本书。")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        TingyeIntentRouter.dispatch(.continueListening)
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
