import Foundation

/// マイメニュー・履歴・検索で選んだ1品。量（g）だけを直す。栄養はサーバーが読み直して計算する。
struct PickedItem: Identifiable, Sendable {
    enum Source: Hashable, Sendable {
        case food(code: String)
        case past(itemId: String)
    }

    /// 1回に記録できる品目の数（dashboard の MAX_ITEMS）
    static let maxCount = 30

    let id = UUID()
    var source: Source
    var name: String
    var grams: Double
    var per100: [String: Double]
    var unit: FoodUnit?
    /// 履歴の品目の画像（写真を付けなければ、記録にこれを付ける）
    var picture: Picture?
    /// 履歴の品目を、前に記録した場所（記録する画面の既定にする）
    var place: PlaceValue?

    func value(_ key: String) -> Double { (per100[key] ?? 0) * grams / 100 }

    /// ±ボタン1回分
    var step: Double { unit?.grams ?? 10 }

    mutating func adjust(by delta: Double) {
        grams = min(5000, max(unit.map { $0.grams / 2 } ?? 1, ((grams + delta) * 10).rounded() / 10))
    }

    /// POST /api/meals の menuItems / pickedItems（dashboard の web と同じ形。過去の品目の label はサーバーは読まず、送れなかったときに直す画面で名前を出すため）
    static func json(_ items: [PickedItem], menu: Bool) -> String {
        let list: [[String: Any]] = items.map { item in
            switch item.source {
            case .past(let itemId): ["kind": "past", "itemId": itemId, "label": item.name, "grams": item.grams]
            case .food(let code):
                menu ? ["foodCode": code, "label": item.name, "grams": item.grams]
                     : ["kind": "food", "foodCode": code, "label": item.name, "grams": item.grams]
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: list, options: .sortedKeys)) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
