import Foundation

/// dashboard の app/lib/meal-model.ts の写し（使うフィールドだけ）。向こうを変えたら、ここも直す。
struct MealsModelDTO: Decodable, Sendable {
    var today: String
    var day: String
    var meals: [MealDTO]
    var inbox: [MealDTO]
    var body: BodyDTO
    var recentPlaces: [RecentPlaceDTO]
    var menus: [MenuDTO]
    /// その日に効いている目標（未設定なら nil）
    var target: TargetRow?
}

struct RecentPlaceDTO: Decodable, Hashable, Sendable {
    var name: String
    var url: String
}

struct BodyDTO: Decodable, Sendable {
    var today: BodyLogDTO?
    var latest: BodyLogDTO?
    /// その日より前の最後の記録（dashboard の版によっては無い）
    var previous: BodyLogDTO?
}

struct BodyLogDTO: Decodable, Sendable {
    var day: String
    var weightKg: Double
    var bodyFatPct: Double?
}

enum PlaceKind: String, CaseIterable, Sendable {
    case home, out

    var label: String { self == .home ? "家" : "外食" }
}

enum MealType: String, Decodable, CaseIterable, Sendable {
    case breakfast, lunch, dinner, snack

    var label: String {
        switch self {
        case .breakfast: "朝"
        case .lunch: "昼"
        case .dinner: "夜"
        case .snack: "間食"
        }
    }

    /// 場所の既定（dashboard の defaultPlaceKind と同じ）
    var defaultPlaceKind: PlaceKind { self == .lunch || self == .snack ? .out : .home }
}

enum MealStatus: String, Decodable, Sendable {
    case pending, analyzing, ready, failed, confirmed

    var label: String {
        switch self {
        case .pending: "解析待ち"
        case .analyzing: "解析中"
        case .ready: "確認待ち"
        case .failed: "解析できませんでした"
        case .confirmed: "確定"
        }
    }

    /// 人が確かめる番のもの（解析が終わった・失敗した）
    var needsReview: Bool { self == .ready || self == .failed }

    /// 解析が終わっていて、合計に数えるもの（countsInTotals と同じ）
    var countsInTotals: Bool { self == .ready || self == .confirmed }
}

struct MealItemDTO: Decodable, Identifiable, Sendable {
    var id: String
    var name: String
    var grams: Double
    var nameTh: String?
    var source: String?
    var confidence: Double?
    var portionNote: String?
    var per100: [String: Double]?
    var hasExtra: Bool?
    var ingredients: JSONValue?
    var detail: JSONValue?
}

struct MealNotesDTO: Decodable, Sendable {
    var questions: [String]?
}

struct MealDTO: Decodable, Identifiable, Sendable {
    var id: String
    var eatenAt: String
    var day: String
    var mealType: MealType
    var placeName: String
    var status: MealStatus
    var error: String
    var note: String
    var photoIds: [String]
    var items: [MealItemDTO]
    /// キーは dashboard の NutrientKey（kcal・protein・fat・carbs …）
    var totals: [String: Double]
    var placeKind: String?
    var placeUrl: String?
    var notes: MealNotesDTO?
    /// 「確かめたいこと」への本人の答え（dashboard の版によっては無い）
    var answers: [QuestionAnswer]?
    /// 最後に変わった時刻（dashboard の版によっては無い）。保存のときに送り返す（DESIGN §5.5）
    var updatedAt: String?

    var kcal: Double { totals["kcal"] ?? 0 }
}

extension Array where Element == MealDTO {
    func total(_ key: String) -> Double {
        filter(\.status.countsInTotals).reduce(0) { $0 + ($1.totals[key] ?? 0) }
    }
}
