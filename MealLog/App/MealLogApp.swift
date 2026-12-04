import BackgroundTasks
import SwiftUI

@main
struct MealLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environment(model)
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run(model)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping @Sendable () -> Void) {
        UploadService.shared.setSystemCompletion(completionHandler)
    }
}

/// OS が都合のよいときに起こす。送信待ちを送るだけ（送るものが無ければ通信しない）。
enum BackgroundRefresh {
    static let identifier = "com.hiraku.MealLog.refresh"
    static let lastRunKey = "backgroundRefresh.lastRun"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @MainActor
    static func run(_ model: AppModel) async {
        UserDefaults.standard.set(Date.now, forKey: lastRunKey)
        schedule()
        await model.outbox.resume()
        await model.checkAnalysis(notify: true)
    }
}
