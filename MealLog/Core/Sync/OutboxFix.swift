import Foundation

/// サーバーが断った送信待ちを直した内容（DESIGN §7.1 の「直して送る」）。写真はそのまま送る。
struct OutboxFix {
    struct Row: Identifiable {
        let id = UUID()
        var name: String
        var grams: Double
        /// 量のほかは、送るときにそのまま返す
        fileprivate let raw: [String: Any]
    }

    var eatenAt: Date
    var mealType: MealType
    var place: PlaceValue
    var note: String
    var rows: [Row]
    let usesItems: Bool

    init(_ item: OutboxMeal) {
        eatenAt = item.eatenAt
        mealType = MealType(rawValue: item.mealType) ?? .snack
        place = PlaceValue(kind: PlaceKind(rawValue: item.placeKind) ?? .home, name: item.placeName, url: item.placeURL)
        note = item.note
        usesItems = !item.itemsField.isEmpty
        let list = (try? JSONSerialization.jsonObject(with: Data(item.itemsJSON.utf8))) as? [[String: Any]] ?? []
        rows = list.map {
            Row(name: $0["label"] as? String ?? "前に記録した品目", grams: ($0["grams"] as? NSNumber)?.doubleValue ?? 0, raw: $0)
        }
    }

    /// 送る前に分かる問題。無ければ nil
    var problem: String? {
        if usesItems {
            if rows.isEmpty { return "品目を1つ以上残してください" }
            if rows.count > PickedItem.maxCount { return "品目は\(PickedItem.maxCount)個までです（いま\(rows.count)個）。減らしてください" }
            if rows.contains(where: { !($0.grams > 0 && $0.grams <= 5000) }) { return "量は0より大きく5000g以下にしてください" }
        }
        if place.kind == .out, !place.url.isEmpty, PlaceURL.extract(place.url) == nil { return "地図の URL を直してください" }
        return nil
    }

    func apply(to item: OutboxMeal) {
        item.eatenAt = eatenAt
        item.mealType = mealType.rawValue
        item.placeKind = place.kind.rawValue
        item.placeName = place.kind == .out ? place.name : ""
        item.placeURL = place.kind == .out ? PlaceURL.extract(place.url) ?? "" : ""
        item.note = note
        guard usesItems else { return }
        let list = rows.map { row in row.raw.merging(["grams": row.grams]) { $1 } }
        if let data = try? JSONSerialization.data(withJSONObject: list, options: .sortedKeys) { item.itemsJSON = String(decoding: data, as: UTF8.self) }
    }
}

extension OutboxMeal {
    /// 直して送れるのは、サーバーが内容を断ったものだけ。通信の失敗が続いたものは、実は届いていることがあり、
    /// 直しても同じ clientRequestId の前の内容が返るので、直した分が黙って消える
    var canFix: Bool { stateValue == .failed && attempts < RetryPolicy.maxAttempts }
}
