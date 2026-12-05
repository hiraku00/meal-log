import Foundation

/// 成分表を端末に持って、端末の中で探す（検索のたびに D1 を読まない）。
/// 取り直しの確認は1日1回まで（全件は約2,500行を読む）。
@MainActor
final class FoodCatalog {
    static let shared = FoodCatalog()
    private static let checkedKey = "foods.checkedAt"
    private var export: FoodExportDTO?
    /// 名前をあらかじめ正規化しておく（検索のたびに約2,500件を変換しない）
    private var index: [Entry] = []
    private let file = URL.cachesDirectory.appending(path: "foods.json")

    struct Entry: Sendable {
        var food: FoodDTO
        var folded: String
    }

    /// 端末に持っている成分表（設定の「端末の状態」に出す）
    struct Status: Sendable {
        var count: Int
        var version: String
        var checkedAt: Date?
    }

    var status: Status? {
        export.map { Status(count: $0.foods.count, version: $0.version, checkedAt: UserDefaults.standard.object(forKey: Self.checkedKey) as? Date) }
    }

    /// force: 1日1回の決まりを待たずに確かめる（人が「今すぐ」を押したとき。変わっていなければ 304 で中身は読まない）
    func load(client: APIClient?, force: Bool = false) async throws {
        if export == nil, let data = try? Data(contentsOf: file) {
            await use(try? JSONDecoder().decode(FoodExportDTO.self, from: data))
        }
        let checked = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date
        if !force, export != nil, let checked, Date.now.timeIntervalSince(checked) < 86400 { return }
        guard let client else { return }
        if let data = try await client.foodsExport(version: export?.version) {
            await use(try JSONDecoder().decode(FoodExportDTO.self, from: data))
            try? data.write(to: file, options: .atomic)
        }
        UserDefaults.standard.set(Date.now, forKey: Self.checkedKey)
    }

    private func use(_ new: FoodExportDTO?) async {
        guard let new else { return }
        let foods = new.foods
        index = await Task.detached(priority: .userInitiated) { Self.makeIndex(foods) }.value
        export = new
    }

    func search(_ term: String) -> [FoodDTO] {
        Self.search(term, in: index)
    }

    nonisolated static func makeIndex(_ foods: [FoodDTO]) -> [Entry] {
        foods.map { Entry(food: $0, folded: fold($0.name)) }
    }

    nonisolated static func search(_ term: String, in foods: [FoodDTO], limit: Int = 20) -> [FoodDTO] {
        search(term, in: makeIndex(foods), limit: limit)
    }

    /// ひらがな・カタカナ、全角・半角を区別しない。自分の食品が先、短い名前が先（dashboard と同じ並び）
    nonisolated static func search(_ term: String, in index: [Entry], limit: Int = 20) -> [FoodDTO] {
        let words = term.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }
        guard !words.isEmpty else { return [] }
        return Array(index.filter { entry in words.allSatisfy { entry.folded.contains($0) } }
            .map(\.food)
            .sorted { ($0.source == "custom" ? 0 : 1, $0.name.count, $0.code) < ($1.source == "custom" ? 0 : 1, $1.name.count, $1.code) }
            .prefix(limit))
    }

    nonisolated static func fold(_ text: String) -> String {
        let wide = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        let full = wide.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? wide
        return (full.applyingTransform(.hiraganaToKatakana, reverse: false) ?? full).lowercased()
    }
}
