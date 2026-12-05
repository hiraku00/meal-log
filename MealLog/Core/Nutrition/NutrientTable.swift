import Foundation

/// 23項目。dashboard の app/lib/meal-nutrients.ts の NUTRIENTS の写し（並び・名前・単位・桁）。
struct NutrientInfo: Sendable, Identifiable {
    enum Group: String, Sendable, CaseIterable {
        case main, vitamin, mineral, other

        var label: String {
            switch self {
            case .main: "主な栄養素"
            case .vitamin: "ビタミン"
            case .mineral: "ミネラル"
            case .other: "その他"
            }
        }
    }

    var key: String
    var label: String
    var unit: String
    var group: Group
    var digits: Int

    var id: String { key }

    func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    static let all: [NutrientInfo] = [
        .init(key: "kcal", label: "エネルギー", unit: "kcal", group: .main, digits: 0),
        .init(key: "protein", label: "たんぱく質", unit: "g", group: .main, digits: 1),
        .init(key: "fat", label: "脂質", unit: "g", group: .main, digits: 1),
        .init(key: "carbs", label: "炭水化物", unit: "g", group: .main, digits: 1),
        .init(key: "sugar", label: "糖質", unit: "g", group: .main, digits: 1),
        .init(key: "fiber", label: "食物繊維", unit: "g", group: .main, digits: 1),
        .init(key: "salt", label: "塩分", unit: "g", group: .main, digits: 1),
        .init(key: "vit_a", label: "ビタミンA", unit: "µg", group: .vitamin, digits: 0),
        .init(key: "vit_b1", label: "ビタミンB1", unit: "mg", group: .vitamin, digits: 2),
        .init(key: "vit_b2", label: "ビタミンB2", unit: "mg", group: .vitamin, digits: 2),
        .init(key: "vit_b6", label: "ビタミンB6", unit: "mg", group: .vitamin, digits: 2),
        .init(key: "vit_b12", label: "ビタミンB12", unit: "µg", group: .vitamin, digits: 1),
        .init(key: "vit_c", label: "ビタミンC", unit: "mg", group: .vitamin, digits: 0),
        .init(key: "vit_d", label: "ビタミンD", unit: "µg", group: .vitamin, digits: 1),
        .init(key: "vit_e", label: "ビタミンE", unit: "mg", group: .vitamin, digits: 1),
        .init(key: "potassium", label: "カリウム", unit: "mg", group: .mineral, digits: 0),
        .init(key: "calcium", label: "カルシウム", unit: "mg", group: .mineral, digits: 0),
        .init(key: "magnesium", label: "マグネシウム", unit: "mg", group: .mineral, digits: 0),
        .init(key: "iron", label: "鉄", unit: "mg", group: .mineral, digits: 1),
        .init(key: "phosphorus", label: "リン", unit: "mg", group: .mineral, digits: 0),
        .init(key: "zinc", label: "亜鉛", unit: "mg", group: .mineral, digits: 1),
        .init(key: "folate", label: "葉酸", unit: "µg", group: .vitamin, digits: 0),
        .init(key: "cholesterol", label: "コレステロール", unit: "mg", group: .other, digits: 0),
    ]
}
