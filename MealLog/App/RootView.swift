import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if model.credentials == nil {
                // 接続情報が無いうちは、接続の設定だけを出す（DESIGN §8.10）
                NavigationStack { ConnectionView() }
            } else {
                TabView {
                    Tab("今日", systemImage: "fork.knife") { TodayView() }
                    Tab("設定", systemImage: "gearshape") { SettingsView() }
                }
            }
        }
        .onChange(of: phase, initial: true) { _, newPhase in
            if newPhase == .background {
                model.stopPolling()
                BackgroundRefresh.schedule()
            }
            guard newPhase == .active else { return }
            model.importConnectionFile()
            Task {
                await model.outbox.resume()
                // 閉じているあいだに終わった解析があれば取り直す
                if await model.checkAnalysis(notify: false) { await model.refresh() } else { await model.refreshIfStale() }
                model.startPolling()
            }
        }
    }
}
