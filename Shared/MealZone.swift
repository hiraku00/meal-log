import Foundation

/// 食事の時刻と「日」に使う時間帯。普段は Asia/Bangkok、日本に滞在している期間だけ Asia/Tokyo（端末の設定には従わない）。
/// dashboard の `app/lib/meal-time.ts`（`JAPAN_STAYS`）と同じ期間・同じ規則にする。片方だけ直すと、日の境目がずれる。
enum MealZone {
    struct Stay: Sendable {
        /// 日本時間にする最初の日（YYYY-MM-DD）
        var from: String
        /// 日本時間にする最後の日。帰る日が決まるまでは nil（ずっと日本時間）
        var to: String?
    }

    /// 帰ったら to を埋め、次の滞在は行を足す
    static let japanStays = [Stay(from: "2026-12-26", to: nil)]

    static let bangkok = TimeZone(identifier: "Asia/Bangkok")!
    static let japan = TimeZone(identifier: "Asia/Tokyo")!

    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// YYYY-MM-DD
    static func day(of date: Date, in zone: TimeZone) -> String {
        let parts = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// その瞬間の時間帯。始まりはバンコクの0時（前日の深夜の食事を滞在の初日へ動かさない）、終わりは日本の24時
    static func zone(at date: Date, stays: [Stay] = japanStays) -> TimeZone {
        let bangkokDay = day(of: date, in: bangkok)
        let japanDay = day(of: date, in: japan)
        return stays.contains { stay in bangkokDay >= stay.from && stay.to.map { japanDay <= $0 } ?? true } ? japan : bangkok
    }

    /// その日（YYYY-MM-DD）の時間帯
    static func zone(ofDay day: String, stays: [Stay] = japanStays) -> TimeZone {
        stays.contains { stay in day >= stay.from && stay.to.map { day <= $0 } ?? true } ? japan : bangkok
    }
}
