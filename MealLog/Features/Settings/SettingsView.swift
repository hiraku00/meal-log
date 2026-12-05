import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(CaptureModel.saveToLibraryKey) private var saveToLibrary = true
    @State private var editingTarget = false

    var body: some View {
        NavigationStack {
            Form {
                NavigationLink("マイメニュー") { MenuListView() }
                Button("目標（1日の目安）") { editingTarget = true }
                NavigationLink("接続") { ConnectionView() }
                NavigationLink("端末の状態") { DeviceStatusView() }
                Toggle("撮った写真をライブラリにも保存", isOn: $saveToLibrary)
                if !model.outbox.items.isEmpty {
                    Section("送信待ち \(model.outbox.items.count)件") {
                        ForEach(model.outbox.items) { OutboxRow(item: $0) }
                    }
                }
                Button("キャッシュを消す", role: .destructive) {
                    model.clearCache()
                    Task { await model.refresh() }
                }
            }
            .navigationTitle("設定")
            .sheet(isPresented: $editingTarget) { TargetEditor() }
        }
    }
}

struct DeviceStatusView: View {
    @Environment(AppModel.self) private var model

    private func dateTime(_ date: Date?) -> String {
        date?.formatted(.dateTime.month().day().hour().minute()) ?? "-"
    }

    var body: some View {
        let expiration = ProvisioningInfo.expirationDate()
        let rebuild = RebuildStatus.load()
        Form {
            Section {
                if let expiration {
                    let days = DeviceSchedule.days(until: expiration)
                    LabeledContent("証明書の有効期限", value: "\(expiration.formatted(.dateTime.month().day()))（あと\(days)日）")
                        .foregroundStyle(days <= 2 ? Color.red : Color.primary)
                } else {
                    LabeledContent("証明書の有効期限", value: "分かりません")
                }
            } header: {
                Text("証明書")
            } footer: {
                Text("""
                無料の Apple ID では、アプリを動かす許可証（provisioning profile）が7日で切れます。切れるとアプリが起動しなくなりますが、データは消えません。切れる前に Mac が自動で入れ直すので、通常は何もしなくて大丈夫です。

                起動できなくなっていたら:
                1. iPhone のロックを解除して Mac につなぐ
                2. 自動の再ビルドを待つ
                3. 設定 → 一般 → VPN とデバイス管理 → 信頼
                """)
            }
            Section {
                if let rebuild {
                    LabeledContent("最終リビルド", value: dateTime(rebuild.lastRebuildSuccessAt))
                    LabeledContent("最後の試行", value: "\(dateTime(rebuild.lastRebuildAttemptAt))　\(rebuild.resultLabel)")
                    if let next = rebuild.nextRunAt {
                        let days = DeviceSchedule.days(until: next)
                        LabeledContent("次回の実行予定", value: days > 0 ? "\(next.formatted(.dateTime.month().day()))以降（あと\(days)日）" : "次の確認で実行")
                    }
                } else {
                    Text("まだ記録がありません")
                }
            } header: {
                Text("Mac 側の自動処理")
            } footer: {
                Text("Mac が30分おきに確認し、前の成功から5日たつと入れ直します。")
            }
            Section {
                LabeledContent("送信待ち", value: "\(model.outbox.items.count)件")
                if let oldest = model.outbox.items.first {
                    LabeledContent("いちばん古いもの", value: dateTime(oldest.createdAt))
                }
            } header: {
                Text("データ")
            } footer: {
                Text("記録と写真の正本は dashboard にあるので、Mac へのバックアップはしていません。端末にだけあるのは送信待ちです。アプリで撮った写真は写真ライブラリにも保存します（設定で止められます）。")
            }
            Section("バックグラウンド更新") {
                let lastRun = UserDefaults.standard.object(forKey: BackgroundRefresh.lastRunKey) as? Date
                LabeledContent("最後に動いた", value: lastRun?.formatted(date: .abbreviated, time: .shortened) ?? "まだ")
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
