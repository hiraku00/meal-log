import Foundation

/// 成分表を端末に持って、端末の中で探す（検索のたびに D1 を読まない）。
/// 取り直しの確認は1日1回まで（全件は約2,500行を読む）。
@MainActor
final class FoodCatalog {
    static let shared = FoodCatalog()
    private static let checkedKey = "foods.checkedAt"
    private var export: FoodExportDTO?
    private let file = URL.cachesDirectory.appending(path: "foods.json")

    func load(client: APIClient?) async throws {
        if export == nil, let data = try? Data(contentsOf: file) {
            export = try? JSONDecoder().decode(FoodExportDTO.self, from: data)
        }
        let checked = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date
        if export != nil, let checked, Date.now.timeIntervalSince(checked) < 86400 { return }
        guard let client else { return }
        if let data = try await client.foodsExport(version: export?.version) {
            export = try JSONDecoder().decode(FoodExportDTO.self, from: data)
            try? data.write(to: file, options: .atomic)
        }
        UserDefaults.standard.set(Date.now, forKey: Self.checkedKey)
    }

    func search(_ term: String) -> [FoodDTO] {
        Self.search(term, in: export?.foods ?? [])
    }

    /// ひらがな・カタカナ、全角・半角を区別しない。自分の食品が先、短い名前が先（dashboard と同じ並び）
    nonisolated static func search(_ term: String, in foods: [FoodDTO], limit: Int = 20) -> [FoodDTO] {
        let words = term.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        guard !words.isEmpty else { return [] }
        return Array(foods.filter { food in
            let name = fold(food.name)
            return words.allSatisfy { name.contains($0) }
        }
        .sorted { ($0.source == "custom" ? 0 : 1, $0.name.count, $0.code) < ($1.source == "custom" ? 0 : 1, $1.name.count, $1.code) }
        .prefix(limit))
    }

    nonisolated static func fold(_ text: String) -> String {
        let wide = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        let full = wide.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? wide
        return (full.applyingTransform(.hiraganaToKatakana, reverse: false) ?? full).lowercased()
    }
}
