import Foundation
import Testing
@testable import MealLog

/// 全体の見直し（A・B1・B2）で直したところ
struct ReviewFixTests {
    @Test func answersCombineYesNoAndAWordAndSkipUnansweredQuestions() {
        let questions = ["ご飯は全部食べましたか?", "肉は鶏肉でしたか?", "ソースは使いましたか?"]
        let answers = QuestionAnswer.compose(questions: questions, choices: [questions[0]: "はい", questions[1]: "いいえ"], texts: [questions[1]: " 豚 ", questions[2]: "  "])
        #expect(answers == [QuestionAnswer(question: questions[0], answer: "はい"), QuestionAnswer(question: questions[1], answer: "いいえ、豚")])
    }

    @Test func extraIsAddedToTheEndOfTheMemo() {
        #expect(QuestionAnswer.memo("汁は残した。", adding: " ソースは\n小皿1杯 ") == "汁は残した。ソースは 小皿1杯")
        #expect(QuestionAnswer.memo("", adding: "ソースなし") == "ソースなし")
        #expect(QuestionAnswer.memo("汁は残した", adding: "  ") == "汁は残した")
    }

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

    @Test func aStaleSaveIsToldApartFromOtherConflicts() {
        let stale = Data(#"{"error":"ほかの画面で直されていました。","code":"stale"}"#.utf8)
        #expect(throws: APIError.self) { try APIClient.check(status: 409, data: stale) }
        do { try APIClient.check(status: 409, data: stale) } catch APIError.stale(let message) {
            #expect(message == "ほかの画面で直されていました。")
        } catch { Issue.record("stale として扱われなかった: \(error)") }
        do { try APIClient.check(status: 409, data: Data(#"{"error":"解析中"}"#.utf8)) } catch APIError.server(let status, _) {
            #expect(status == 409)
        } catch { Issue.record("解析中の 409 が stale になった") }
    }

    @Test func theOpenedTimeIsSentOnlyWhenKnown() throws {
        var update = MealUpdate(confirm: false, eatenAt: .now, mealType: .lunch, placeKind: .home, placeName: "", placeUrl: "", note: "", items: [])
        #expect(!String(decoding: try JSONEncoder().encode(update), as: UTF8.self).contains("baseUpdatedAt"))
        update.baseUpdatedAt = "2026-12-01T05:20:00.000Z"
        #expect(String(decoding: try JSONEncoder().encode(update), as: UTF8.self).contains(#""baseUpdatedAt":"2026-12-01T05:20:00.000Z""#))
    }

    @Test func onlyAnItemMadeOfOneFoodHasUnits() throws {
        let one = try JSONDecoder().decode(MealItemDTO.self, from: Data(#"{"id":"a","name":"ご飯","grams":150,"ingredients":[{"label":"めし","grams":150,"foodCode":"T01"}]}"#.utf8))
        let two = try JSONDecoder().decode(MealItemDTO.self, from: Data(#"{"id":"b","name":"丼","grams":300,"ingredients":[{"label":"めし","grams":200,"foodCode":"T01"},{"label":"肉","grams":100,"foodCode":"T02"}]}"#.utf8))
        #expect(EditItem(one).singleFoodCode == "T01")
        #expect(EditItem(two).singleFoodCode == nil)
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

/// 設計の残り（23項目・体重の前回差）
struct RemainingDesignTests {
    @Test func theNutrientListMatchesTheServersTwentyThreeKeys() {
        #expect(NutrientInfo.all.count == 23)
        #expect(Set(NutrientInfo.all.map(\.key)).count == 23)
        #expect(NutrientInfo.all.first { $0.key == "vit_b1" }?.format(0.123) == "0.12")
    }

    @Test func theWeightChangeShowsASignAndTheDay() {
        #expect(WeightChange.text(-0.34, since: "2026-12-03") == "前回（12/3）から −0.3kg")
        #expect(WeightChange.text(0.26, since: "2026-11-30") == "前回（11/30）から +0.3kg")
        #expect(WeightChange.text(0.02, since: "2026-12-04") == "前回（12/4）から ±0.0kg")
    }

    @Test func anOlderServerWithoutThePreviousWeightStillDecodes() throws {
        let body = try JSONDecoder().decode(BodyDTO.self, from: Data(#"{"today":null,"latest":{"day":"2026-12-01","weightKg":60}}"#.utf8))
        #expect(body.previous == nil)
        #expect(body.latest?.weightKg == 60)
    }
}

struct TokenExpiryTests {
    @Test func aPassedExpiryIsNegativeAndTwoWeeksIsSoon() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(TokenExpiry.days(until: now.addingTimeInterval(-86400 * 1.5), now: now) == -2)
        #expect(TokenExpiry.days(until: now.addingTimeInterval(86400 * 14.5), now: now) == 14)
        #expect(TokenExpiry.isSoon(days: 14))
        #expect(!TokenExpiry.isSoon(days: 15))
    }
}
