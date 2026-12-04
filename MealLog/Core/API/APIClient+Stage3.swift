import Foundation

/// 複製・体重・目標・推移・マイメニュー
extension APIClient {
    func copyMeal(id: String, eatenAt: Date, mealType: MealType) async throws {
        try await json("POST", "api/meals/\(id)", body: try JSONSerialization.data(withJSONObject: ["action": "copy", "eatenAt": MealClock.iso(eatenAt), "mealType": mealType.rawValue]))
    }

    func saveBody(day: String, weightKg: Double, bodyFatPct: Double?) async throws {
        var body: [String: Any] = ["day": day, "weightKg": weightKg]
        if let bodyFatPct { body["bodyFatPct"] = bodyFatPct }
        try await json("PUT", "api/meals/body", body: try JSONSerialization.data(withJSONObject: body))
    }

    func deleteBody(day: String) async throws {
        var request = request(path: "api/meals/body", query: [URLQueryItem(name: "day", value: day)])
        request.httpMethod = "DELETE"
        _ = try await send(request)
    }

    func targets(day: String) async throws -> TargetRow? {
        let (data, _) = try await send(request(path: "api/meals/targets", query: [URLQueryItem(name: "date", value: day)]))
        guard let decoded = try? JSONDecoder().decode(TargetsDTO.self, from: data) else { throw APIError.invalidResponse }
        return decoded.row
    }

    func saveTarget(_ row: TargetRow) async throws {
        try await json("PUT", "api/meals/targets", body: try JSONEncoder().encode(row))
    }

    func stats(from: String, to: String) async throws -> StatsDTO {
        let (data, _) = try await send(request(path: "api/meals/stats", query: [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)]))
        guard let decoded = try? JSONDecoder().decode(StatsDTO.self, from: data) else { throw APIError.invalidResponse }
        return decoded
    }

    /// id が nil なら作る
    func saveMenu(id: String?, _ menu: MenuInput) async throws {
        try await json(id == nil ? "POST" : "PUT", id.map { "api/meals/menus/\($0)" } ?? "api/meals/menus", body: try JSONEncoder().encode(menu))
    }

    func deleteMenu(id: String) async throws {
        try await json("DELETE", "api/meals/menus/\(id)")
    }
}

/// POST /api/meals/menus の本文
struct MenuInput: Encodable, Sendable {
    struct Item: Encodable, Sendable {
        var foodCode, label: String
        var grams: Double
        var unitName: String?
        var unitGrams: Double?
    }

    var name: String
    var mealType: String
    var items: [Item]
}
