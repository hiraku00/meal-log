import Foundation
import Testing
@testable import MealLog

/// 全体の見直し（A・B1・B2）で直したところ
struct ReviewFixTests {
    @Test func photoCacheDropsTheOldestFilesOverTheLimit() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "prune-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for (index, name) in ["old", "middle", "new"].enumerated() {
            let file = directory.appending(path: "\(name).jpg")
            try Data(count: 100).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index) * 1000)], ofItemAtPath: file.path())
        }
        PhotoCache.prune(directory, limit: 250)
        let left = try FileManager.default.contentsOfDirectory(atPath: directory.path()).sorted()
        #expect(left == ["middle.jpg", "new.jpg"])
    }

    @Test func searchWithAPreparedIndexKeepsTheOrder() {
        let foods = [FoodDTO(code: "1", name: "ぶた　ばら　脂身つき", source: "mext", per100: [:]),
                     FoodDTO(code: "2", name: "ブタ丼のたれ", source: "custom", per100: [:])]
        let index = FoodCatalog.makeIndex(foods)
        #expect(FoodCatalog.search("ﾌﾞﾀ", in: index).map(\.code) == ["2", "1"])
        #expect(FoodCatalog.search("  ", in: index).isEmpty)
    }

    @Test func savingSendsTheMemo() throws {
        let update = MealUpdate(confirm: true, eatenAt: .now, mealType: .lunch, placeKind: .out, placeName: "店", placeUrl: "",
                                note: "半分残した", items: [])
        let sent = String(decoding: try JSONEncoder().encode(update), as: UTF8.self)
        #expect(sent.contains(#""note":"半分残した""#))
        #expect(sent.contains(#""confirm":true"#))
    }

    @Test func onlyFinishedAnalysesNeedReview() {
        #expect(MealStatus.allReviewable == [.ready, .failed])
    }
}

private extension MealStatus {
    static var allReviewable: [MealStatus] {
        [.pending, .analyzing, .ready, .failed, .confirmed].filter(\.needsReview)
    }
}
