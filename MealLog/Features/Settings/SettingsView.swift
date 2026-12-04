import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink("接続") { ConnectionView() }
                NavigationLink("端末の状態") { DeviceStatusView() }
                Button("キャッシュを消す", role: .destructive) {
                    model.clearCache()
                    Task { await model.refresh() }
                }
            }
            .navigationTitle("設定")
        }
    }
}

struct DeviceStatusView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let expiration = ProvisioningInfo.expirationDate()
        let rebuild = RebuildStatus.load()
        Form {
            Section("署名") {
                if let expiration {
                    LabeledContent("期限", value: expiration.formatted(date: .abbreviated, time: .shortened))
                    if expiration.timeIntervalSinceNow < 2 * 86400 {
                        Label("残り2日以下です", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }
                } else {
                    Text("分かりません（シミュレーター）")
                }
            }
            Section("再ビルド（Mac）") {
                if let rebuild {
                    LabeledContent("最後の試行", value: rebuild.lastRebuildAttemptAt?.formatted(date: .abbreviated, time: .shortened) ?? "-")
                    LabeledContent("結果", value: rebuild.lastRebuildResult ?? "-")
                    LabeledContent("最後の成功", value: rebuild.lastRebuildSuccessAt?.formatted(date: .abbreviated, time: .shortened) ?? "-")
                } else {
                    Text("まだ記録がありません")
                }
            }
            Section("dashboard") {
                LabeledContent("最後に成功", value: model.lastSuccessAt?.formatted(date: .omitted, time: .shortened) ?? "-")
                LabeledContent("最後のエラー", value: model.errorMessage ?? "なし")
                LabeledContent("API の版", value: model.serverAPIVersion.map(String.init) ?? "-")
            }
        }
        .navigationTitle("端末の状態")
    }
}
