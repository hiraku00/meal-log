import Foundation

/// マイメニュー・履歴・成分表（dashboard の meal-model.ts / meal-stats.ts の写し。使うフィールドだけ）
struct MenuDTO: Decodable, Identifiable, Sendable {
    var id: String
    var name: String
    /// 空なら「どれでも」
    var mealType: String
    var useCount: Int
    var items: [MenuItemDTO]
}

struct MenuItemDTO: Decodable, Sendable {
    var foodCode: String
    var label: String
    var grams: Double
    var per100: [String: Double]
    var unit: FoodUnit?
}

struct FoodUnit: Decodable, Hashable, Sendable {
    var name: String
    var grams: Double
}

struct HistoryItemDTO: Decodable, Identifiable, Sendable {
    var itemId: String
    var name: String
    var grams: Double
    var per100: [String: Double]
    var count: Int
    var imageId: String?
    var photoId: String?
    /// 最後に記録したときの場所（古いサーバーの応答には無い）
    var placeKind: String?
    var placeName: String?
    var placeUrl: String?
    var id: String { itemId }
    var place: PlaceValue? {
        guard let kind = placeKind.flatMap(PlaceKind.init(rawValue:)) else { return nil }
        return PlaceValue(kind: kind, name: placeName ?? "", url: placeUrl ?? "")
    }
    /// 差し替えた画像が先、無ければ最初の写真
    var picture: Picture? { imageId.map(Picture.item) ?? photoId.map(Picture.photo) }
}

struct HistoryDTO: Decodable, Sendable {
    var items: [HistoryItemDTO]
}

/// POST /api/meals/place-link の応答
struct PlaceLinkDTO: Decodable, Sendable {
    var url: String
    var name: String?
}

struct FoodDTO: Codable, Identifiable, Sendable {
    var code: String
    var name: String
    var source: String
    var per100: [String: Double]
    var id: String { code }
}

struct FoodExportDTO: Codable, Sendable {
    var version: String
    var foods: [FoodDTO]
}
