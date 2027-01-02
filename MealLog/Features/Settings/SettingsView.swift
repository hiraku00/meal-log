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
    @State private var foods: FoodCatalog.Status?
    @State private var checkingFoods = false
    @State private var foodsError: String?
    /// 接続のトークンの期限（Cloudflare で作ったときの期限を、人が書き留める。0 は未設定）
    @AppStorage(TokenExpiry.key) private var tokenExpiry: Double = 0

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
                Text("Mac が30分おきに確認し、前の成功から5日たつか、許可証の残りが2日以下になると入れ直します。")
            }
            Section {
                LabeledContent("送信待ち", value: "\(model.outbox.items.count)件")
                if let oldest = model.outbox.items.first {
                    LabeledContent("いちばん古いもの", value: dateTime(oldest.createdAt))
                }
            } header: {
                Text("データ")
            } footer: {
                Text("記録と写真の正本は dashboard にあります。端末にだけあるのは送信待ちで、Mac につながったときに自動で写しを取ります。アプリで撮った写真は写真ライブラリにも保存します（設定で止められます）。")
            }
            Section {
                if let foods {
                    LabeledContent("品目", value: "\(foods.count.formatted())件")
                    LabeledContent("版", value: foods.version)
                    LabeledContent("最後に確かめた", value: dateTime(foods.checkedAt))
                } else {
                    Text("まだ取っていません").foregroundStyle(.secondary)
                }
                Button(checkingFoods ? "確かめています…" : "今すぐ確かめる", systemImage: "arrow.clockwise") { checkFoods() }
                    .disabled(checkingFoods || model.client == nil)
                if let foodsError { Text(foodsError).font(.caption).foregroundStyle(.red) }
            } header: {
                Text("成分表")
            } footer: {
                Text("検索は端末の中の成分表で行います。新しい版があるかは1日1回確かめます（変わっていなければ中身は読みません）。")
            }
            Section {
                if tokenExpiry > 0 {
                    let date = Date(timeIntervalSince1970: tokenExpiry)
                    let days = TokenExpiry.days(until: date)
                    DatePicker("トークンの期限", selection: Binding(get: { date }, set: { tokenExpiry = $0.timeIntervalSince1970 }), displayedComponents: .date)
                        .foregroundStyle(TokenExpiry.isSoon(days: days) ? Color.red : Color.primary)
                    Text(days >= 0 ? "あと\(days)日" : "期限を過ぎています").font(.caption)
                        .foregroundStyle(TokenExpiry.isSoon(days: days) ? Color.red : Color.secondary)
                    Button("メモを消す", role: .destructive) { tokenExpiry = 0 }
                } else {
                    Button("期限を書き留める", systemImage: "calendar.badge.plus") {
                        tokenExpiry = Date.now.addingTimeInterval(365 * 86400).timeIntervalSince1970
                    }
                }
            } header: {
                Text("接続のトークン")
            } footer: {
                Text("トークンの期限はアプリからは分からないので、作ったときの期限を書き留めておきます。14日を切ると赤くなります。切れたら Cloudflare で作り直し、「接続」で入れ直します。")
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
        .task {
            if FoodCatalog.shared.status == nil { foods = try? await loadedFoods() } else { foods = FoodCatalog.shared.status }
        }
    }

    private func loadedFoods() async throws -> FoodCatalog.Status? {
        // 端末のファイルを読むだけ（ここでは取りに行かない）
        try await FoodCatalog.shared.load(client: nil)
        return FoodCatalog.shared.status
    }

    private func checkFoods() {
        checkingFoods = true
        foodsError = nil
        Task {
            do {
                try await FoodCatalog.shared.load(client: model.client, force: true)
            } catch {
                foodsError = error.localizedDescription
            }
            foods = FoodCatalog.shared.status
            checkingFoods = false
        }
    }
}

enum TokenExpiry {
    static let key = "connection.tokenExpiry"

    nonisolated static func isSoon(days: Int) -> Bool { days <= 14 }

    /// 過ぎていれば負（DeviceSchedule.days と違い、0 で止めない）
    nonisolated static func days(until date: Date, now: Date = .now) -> Int {
        Int((date.timeIntervalSince(now) / 86400).rounded(.down))
    }
}
