import Foundation

/// 「日」と時刻は、端末の設定に関係なく Asia/Bangkok で決める（dashboard と同じ。DESIGN §14-4）。
enum MealClock {
    static let timeZone = TimeZone(identifier: "Asia/Bangkok")!

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// YYYY-MM-DD
    static func day(of date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// その日の正午（表示と日付の選択に使う）
    static func date(of day: String) -> Date? {
        let numbers = day.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: 12))
    }

    static func shift(_ day: String, by days: Int) -> String {
        guard let date = date(of: day), let moved = calendar.date(byAdding: .day, value: days, to: date) else { return day }
        return self.day(of: moved)
    }

    static func title(of day: String) -> String {
        guard let date = date(of: day) else { return day }
        var style = Date.FormatStyle(locale: Locale(identifier: "ja_JP")).month().day().weekday(.abbreviated)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// 食事の種類の既定（dashboard の defaultMealType と同じ境目）
    static func defaultMealType(at date: Date) -> MealType {
        switch calendar.component(.hour, from: date) {
        case 5..<10: .breakfast
        case 10..<15: .lunch
        case 15..<17: .snack
        default: .dinner
        }
    }

    /// タイのオフセット付きの ISO 8601（送るときの eatenAt）
    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// "2026-01-01T05:10:00.000Z" → "12:10"
    static func parse(_ iso: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(iso)) ?? (try? Date.ISO8601FormatStyle().parse(iso))
    }

    static func timeLabel(_ iso: String) -> String {
        guard let date = parse(iso) else { return "" }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }
}
