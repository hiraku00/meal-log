import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var tab = "today"
    private let actions = QuickActions.shared

    var body: some View {
        Group {
            if model.credentials == nil {
                // 接続情報が無いうちは、接続の設定だけを出す（DESIGN §8.10）
                NavigationStack { ConnectionView() }
            } else {
                TabView(selection: $tab) {
                    Tab("今日", systemImage: "fork.knife", value: "today") { TodayView() }
                    Tab("推移", systemImage: "chart.bar", value: "trends") {
                        TrendsView { day in
                            model.show(day: day)
                            tab = "today"
                        }
                    }
                    Tab("設定", systemImage: "gearshape", value: "settings") { SettingsView() }
                }
                // 撮るのは1タップで（DESIGN §1.1・§8.2）。食事の種類は時刻から決める
                .captureAccessory(isShown: model.openDetails == 0) {
                    Button { actions.requested = .camera } label: {
                        Label("\(MealClock.defaultMealType(at: .now).label)を撮る", systemImage: "camera.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityHint("カメラを開きます")
                }
                .overlay(alignment: .bottom) { undoBar }
                .onChange(of: actions.requested, initial: true) { _, requested in
                    if requested != nil { tab = "today" }
                }
            }
        }
        // 開いたまま日付が変わったとき
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in model.followToday() }
        .onChange(of: phase, initial: true) { _, newPhase in
            if newPhase == .background {
                model.stopPolling()
                model.deletion.commitNow()
                BackgroundRefresh.schedule()
            }
            guard newPhase == .active else { return }
            model.followToday()
            model.importConnectionFile()
            Task {
                await model.outbox.resume()
                // 閉じているあいだに終わった解析があれば取り直す
                if await model.checkAnalysis(notify: false) { await model.refresh() } else { await model.refreshIfStale() }
                model.startPolling()
            }
        }
    }

    @ViewBuilder
    private var undoBar: some View {
        if model.deletion.pending != nil {
            HStack {
                Text("食事を消しました")
                Spacer()
                Button("元に戻す") { model.deletion.undo() }.bold()
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal)
            .padding(.bottom, 120)
        }
    }
}

private extension View {
    /// 詳細ではタブと一緒に隠す。タブを隠しても、この帯は OS が残すことがある（iOS 27.0 で確認）
    @ViewBuilder
    func captureAccessory(isShown: Bool, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown, content: content)
        } else {
            tabViewBottomAccessory(content: content)
        }
    }
}
