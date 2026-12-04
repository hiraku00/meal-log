import Foundation

/// 1日の目安の計算と判定。dashboard の app/lib/meal-targets.ts・meal-dri.ts の写し
/// （画面に出す栄養素だけ。向こうを変えたら、ここも直す）。
enum Nutrient: String, CaseIterable, Sendable {
    case kcal, protein, fat, carbs, sugar, fiber, salt, cholesterol

    var label: String {
        switch self {
        case .kcal: "エネルギー"
        case .protein: "たんぱく質"
        case .fat: "脂質"
        case .carbs: "炭水化物"
        case .sugar: "糖質"
        case .fiber: "食物繊維"
        case .salt: "塩分"
        case .cholesterol: "コレステロール"
        }
    }

    var unit: String {
        switch self {
        case .kcal: "kcal"
        case .cholesterol: "mg"
        default: "g"
        }
    }
}

struct TargetProfile: Codable, Equatable, Sendable {
    var sex: String
    var birthYear: Double
    var heightCm: Double
    var weightKg: Double
    var activity: String
    var kcalAdjust: Double

    static let standard = TargetProfile(sex: "male", birthYear: 1990, heightCm: 170, weightKg: 65, activity: "normal", kcalAdjust: 0)
}

struct PFCRatio: Codable, Equatable, Sendable {
    var p, f, c: Double
    var total: Double { p + f + c }
    static let standard = PFCRatio(p: 20, f: 25, c: 55)
}

struct TargetRow: Codable, Equatable, Sendable {
    var effectiveFrom: String
    var mode: String
    var profile: TargetProfile
    var kcal: Double
    var pfc: PFCRatio
    var overrides: [String: Double]

    /// 目標を設定する前の仮の値
    static let standard = TargetRow(effectiveFrom: "0000-00-00", mode: "manual", profile: .standard, kcal: 2200, pfc: .standard, overrides: [:])

    /// その日に効く行。その日より前の設定が無ければ、いちばん早い設定
    static func effective(_ rows: [TargetRow], on day: String) -> TargetRow? {
        rows.filter { $0.effectiveFrom <= day }.max { $0.effectiveFrom < $1.effectiveFrom }
            ?? rows.min { $0.effectiveFrom < $1.effectiveFrom }
    }

    func energy(on day: String) -> Double {
        mode == "calc" ? Targets.estimatedEnergy(profile, on: day) : kcal
    }

    /// 保存の前の検証。問題が無ければ nil
    func inputError(on day: String) -> String? {
        let p = profile
        if !(p.birthYear >= 1900 && p.birthYear <= 2100) { return "生年が正しくありません。" }
        if !(p.heightCm >= 100 && p.heightCm <= 230) { return "身長は100〜230cmにしてください。" }
        if !(p.weightKg >= 25 && p.weightKg <= 250) { return "体重は25〜250kgにしてください。" }
        if !(p.kcalAdjust >= -1500 && p.kcalAdjust <= 1500) { return "調整は-1500〜1500kcalにしてください。" }
        if ![pfc.p, pfc.f, pfc.c].allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 100 }) { return "PFCの比率は0〜100%にしてください。" }
        if abs(pfc.total - 100) > 0.01 { return "PFCの比率の合計は100%にしてください（いま \(pfc.total.formatted())%）。" }
        let value = energy(on: day)
        if !(value >= 800 && value <= 5000) { return "エネルギーは800〜5000kcalにしてください。" }
        return nil
    }
}

struct NutrientTarget: Equatable, Sendable {
    /// range: 90〜110%が適量 / min: これ以上とりたい / max: これ以下にしたい
    enum Direction: Sendable { case range, min, max }
    var value: Double
    var direction: Direction
}

struct TargetStatus: Equatable, Sendable {
    enum State: Sendable { case low, ok, over }
    var state: State
    /// 色だけに頼らないための文言（単位は画面で付ける）
    var label: String
}

enum Targets {
    private static let ageFrom = [18, 30, 50, 65]
    private static let bmrPerKg: [String: [Double]] = ["male": [23.7, 22.5, 21.8, 21.6], "female": [22.1, 21.9, 20.7, 20.7]]
    static let activityLevels: [(key: String, label: String, factor: Double)] = [("low", "低い", 1.5), ("normal", "ふつう", 1.75), ("high", "高い", 2.0)]

    static func ageBand(_ age: Int) -> Int { max(0, ageFrom.lastIndex { age >= $0 } ?? 0) }

    private static func age(_ profile: TargetProfile, on day: String) -> Int {
        let year = Int(day.prefix(4)) ?? 0
        return year - (profile.birthYear.isFinite ? Int(profile.birthYear) : year)
    }

    private static func round(_ value: Double, _ digits: Int = 0) -> Double {
        let k = pow(10, Double(digits))
        // JavaScript の Math.round と同じ（.5 は正の方向）
        return (value * k + 0.5).rounded(.down) / k
    }

    static func estimatedEnergy(_ profile: TargetProfile, on day: String) -> Double {
        let bmr = (bmrPerKg[profile.sex] ?? bmrPerKg["male"]!)[ageBand(age(profile, on: day))] * profile.weightKg
        let factor = activityLevels.first { $0.key == profile.activity }?.factor ?? 1.75
        return round(bmr * factor + profile.kcalAdjust)
    }

    static func daily(_ row: TargetRow?, on day: String) -> [Nutrient: NutrientTarget] {
        let target = row ?? .standard
        let kcal = target.energy(on: day)
        let female = target.profile.sex == "female"
        let band = ageBand(age(target.profile, on: day))
        var result: [Nutrient: NutrientTarget] = [
            .kcal: .init(value: kcal, direction: .range),
            .protein: .init(value: round(kcal * target.pfc.p / 100 / 4, 1), direction: .min),
            .fat: .init(value: round(kcal * target.pfc.f / 100 / 9, 1), direction: .range),
            .carbs: .init(value: round(kcal * target.pfc.c / 100 / 4, 1), direction: .range),
            .fiber: .init(value: (female ? [18, 18, 18, 17] : [22, 22, 22, 20])[band], direction: .min),
            .salt: .init(value: female ? 6.5 : 7.5, direction: .max),
            .cholesterol: .init(value: 200, direction: .max),
        ]
        func override(_ key: Nutrient) {
            if let value = target.overrides[key.rawValue], value > 0 {
                result[key] = .init(value: value, direction: result[key]?.direction ?? .range)
            }
        }
        for key in Nutrient.allCases where key != .sugar { override(key) }
        result[.sugar] = .init(value: round(max(0, result[.carbs]!.value - result[.fiber]!.value), 1), direction: .range)
        override(.sugar)
        return result
    }

    /// 1食の目安（1日 × 割合）
    static func share(_ daily: [Nutrient: NutrientTarget], of type: MealType) -> [Nutrient: NutrientTarget] {
        let share = switch type {
        case .breakfast: 0.25
        case .lunch, .dinner: 0.35
        case .snack: 0.1
        }
        return daily.mapValues { .init(value: round($0.value * share, 2), direction: $0.direction) }
    }

    static func status(_ value: Double, _ target: NutrientTarget) -> TargetStatus {
        let ratio = target.value > 0 ? value / target.value : 0
        let rest = max(0, target.value - value)
        let excess = max(0, value - target.value)
        func text(_ v: Double) -> String { v >= 100 ? String(Int(round(v))) : round(v, 1).formatted(.number.grouping(.never)) }
        switch target.direction {
        case .range:
            if ratio < 0.9 { return .init(state: .low, label: "あと \(text(rest))") }
            if ratio <= 1.1 { return .init(state: .ok, label: "適量") }
            return .init(state: .over, label: "+\(text(excess))")
        case .min:
            if ratio < 1 { return .init(state: .low, label: "あと \(text(rest))") }
            return .init(state: .ok, label: excess > 0 ? "達成 +\(text(excess))" : "達成")
        case .max:
            if ratio <= 1 { return .init(state: .ok, label: "残り \(text(rest))") }
            return .init(state: .over, label: "+\(text(excess))")
        }
    }
}
