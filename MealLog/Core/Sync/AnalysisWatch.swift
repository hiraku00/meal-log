import Foundation
import UserNotifications

/// 解析を待っている食事。状態を聞いて、終わったら知らせる（DESIGN §7.4）。
/// 24時間たったものは忘れる。最大20件（いつまでも聞き続けない）。
struct AnalysisWatch {
    static let limit = 20
    static let lifetime: TimeInterval = 86400
    private static let key = "analysis.watching"
    var defaults = UserDefaults.standard

    private var entries: [String: Date] {
        get { defaults.dictionary(forKey: Self.key) as? [String: Date] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }

    func ids(now: Date = .now) -> [String] {
        entries.filter { now.timeIntervalSince($0.value) < Self.lifetime }.sorted { $0.value > $1.value }.prefix(Self.limit).map(\.key)
    }

    func add(_ ids: [String], now: Date = .now) {
        var current = entries.filter { now.timeIntervalSince($0.value) < Self.lifetime }
        for id in ids where current[id] == nil { current[id] = now }
        entries = current
    }

    /// 解析が終わっていないものだけを残し、終わった（確認待ち・失敗）食事を返す。消された・確定したものは黙って忘れる
    func settle(asked: [String], statuses: [MealStatusDTO]) -> (finished: [String], changed: Bool) {
        let byId = Dictionary(statuses.map { ($0.id, $0.status) }, uniquingKeysWith: { $1 })
        var current = entries
        var finished: [String] = []
        var changed = false
        for id in asked {
            switch byId[id] {
            case .pending, .analyzing: continue
            case .ready, .failed: finished.append(id)
            case .confirmed, nil: break
            }
            current[id] = nil
            changed = true
        }
        entries = current
        return (finished, changed)
    }

    static func requestPermission() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    static let mealIdKey = "mealId"

    /// 1件だけなら、タップでその食事を開けるように id を付ける
    static func notify(finished: [String]) async {
        let content = UNMutableNotificationContent()
        content.title = "食事の解析が終わりました"
        content.body = finished.count == 1 ? "タップして確かめる" : "確認待ち \(finished.count)件"
        if finished.count == 1, let id = finished.first { content.userInfo = [mealIdKey: id] }
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "analysis", content: content, trigger: nil))
    }
}
