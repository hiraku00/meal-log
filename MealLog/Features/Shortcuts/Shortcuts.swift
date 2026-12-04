import AppIntents
import Observation

/// ショートカットから頼まれたこと。画面が受け取って開く。
@MainActor @Observable
final class QuickActions {
    enum Action { case camera, weight }
    static let shared = QuickActions()
    var requested: Action?
}

struct CaptureMealIntent: AppIntent {
    static let title: LocalizedStringResource = "食事を撮る"
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult {
        QuickActions.shared.requested = .camera
        return .result()
    }
}

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "体重を記録"
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult {
        QuickActions.shared.requested = .weight
        return .result()
    }
}

/// アクションボタン・Siri・Spotlight から呼べる（拡張は作らない。DESIGN §8.12）
struct MealShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureMealIntent(), phrases: ["\(.applicationName)を撮る", "\(.applicationName)の写真を撮る"],
                    shortTitle: "食事を撮る", systemImageName: "camera")
        AppShortcut(intent: LogWeightIntent(), phrases: ["\(.applicationName)で体重を記録"],
                    shortTitle: "体重を記録", systemImageName: "scalemass")
    }
}
