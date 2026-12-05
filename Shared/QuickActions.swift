import AppIntents
import Observation

/// ショートカットやコントロールから頼まれたこと。画面が受け取って開く。
@MainActor @Observable
final class QuickActions {
    /// inbox・meal は解析の通知をタップしたとき（終わったのが1件ならその食事、ほかは確認待ちの一覧を開く）
    enum Action: Equatable { case camera, weight, inbox, meal(String) }
    static let shared = QuickActions()
    var requested: Action?
}

/// アプリとコントロールの両方で使う（前に来る intent は、アプリの側で実行される）
struct CaptureMealIntent: AppIntent {
    static let title: LocalizedStringResource = "食事を撮る"
    static let supportedModes: IntentModes = .foreground

    @MainActor func perform() async throws -> some IntentResult {
        QuickActions.shared.requested = .camera
        return .result()
    }
}
