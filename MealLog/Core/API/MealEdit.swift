import Foundation

/// 直している品目。dashboard の web と同じ形で、全件を送り直す（栄養はサーバーが per100 × grams で計算し直す）。
struct EditItem: Identifiable, Sendable {
    let id: String
    var name: String
    var nameTh: String
    var grams: Double
    var source: String
    var confidence: Double?
    var portionNote: String
    var per100: [String: Double]
    var hasExtra: Bool
    var ingredients: JSONValue
    var detail: JSONValue

    init(_ item: MealItemDTO) {
        id = item.id
        name = item.name
        nameTh = item.nameTh ?? ""
        grams = item.grams
        source = item.source ?? "estimate"
        confidence = item.confidence
        portionNote = item.portionNote ?? ""
        per100 = item.per100 ?? [:]
        hasExtra = item.hasExtra ?? false
        ingredients = item.ingredients ?? .array([])
        detail = item.detail ?? .object([:])
    }

    /// 検索で足した品目
    init(adding picked: PickedItem) {
        id = "new-\(picked.id.uuidString)"
        name = picked.name
        nameTh = ""
        grams = picked.grams
        source = "manual"
        portionNote = ""
        per100 = picked.per100
        hasExtra = true
        if case .food(let code) = picked.source {
            ingredients = .array([.object(["label": .string(picked.name), "grams": .number(picked.grams), "foodCode": .string(code)])])
        } else {
            ingredients = .array([])
        }
        detail = .object([:])
    }

    func value(_ key: String) -> Double { (per100[key] ?? 0) * grams / 100 }

    /// 量を直した品目は「手入力」になる（web と同じ）
    mutating func setGrams(_ new: Double) {
        let clamped = min(5000, max(1, (new * 10).rounded() / 10))
        guard clamped != grams else { return }
        grams = clamped
        source = "manual"
    }
}

/// PUT /api/meals/:id の本文
struct MealUpdate: Encodable, Sendable {
    struct Item: Encodable, Sendable {
        var name, nameTh: String
        var grams: Double
        var source: String
        var confidence: Double?
        var portionNote: String
        var per100: [String: Double]
        var extraUnknown: Bool
        var ingredients, detail: JSONValue
    }

    var confirm: Bool
    var eatenAt, mealType, placeKind, placeName, placeUrl, note: String
    var items: [Item]
    /// 開いたときの updatedAt。ほかの画面で直されていたら 409（stale）になる。nil なら確かめずに上書きする
    var baseUpdatedAt: String?

    init(confirm: Bool, eatenAt: Date, mealType: MealType, placeKind: PlaceKind, placeName: String, placeUrl: String,
         note: String, items: [EditItem]) {
        self.confirm = confirm
        self.eatenAt = MealClock.iso(eatenAt)
        self.mealType = mealType.rawValue
        self.placeKind = placeKind.rawValue
        self.placeName = placeKind == .out ? placeName : ""
        self.placeUrl = placeKind == .out ? placeUrl : ""
        self.note = note
        self.items = items.map {
            Item(name: $0.name, nameTh: $0.nameTh, grams: $0.grams, source: $0.source, confidence: $0.confidence,
                 portionNote: $0.portionNote, per100: $0.per100, extraUnknown: !$0.hasExtra, ingredients: $0.ingredients, detail: $0.detail)
        }
    }
}

struct MealStatusDTO: Decodable, Sendable {
    var id: String
    var status: MealStatus
    var updatedAt: String?
}

extension EditItem {
    /// 品目が成分表の食品1つだけなら、その食品コード（マイメニューの単位を探すのに使う）
    var singleFoodCode: String? {
        guard case .array(let list) = ingredients, list.count == 1,
              case .object(let entry) = list[0], case .string(let code) = entry["foodCode"] else { return nil }
        return code
    }
}
