import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import MealLog

@MainActor
struct OutboxTests {
    final class Sent { var requests: [(URLRequest, URL, UUID)] = [] }

    private func makeOutbox(_ sent: Sent) throws -> (Outbox, OutboxFiles) {
        let container = try ModelContainer(for: OutboxMeal.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let files = OutboxFiles(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = Outbox(container: container, files: files) { sent.requests.append(($0, $1, $2)) }
        return (outbox, files)
    }

    private func start(_ outbox: Outbox) {
        // start() は本物の URLSession とネットワーク監視を動かすので、テストでは接続情報だけを渡す
        outbox.useCredentials { Credentials(baseURL: "https://example.com", clientId: "id", clientSecret: "secret") }
    }

    private func meal() -> OutboxMeal {
        OutboxMeal(eatenAt: .now, mealType: .lunch, placeKind: .out, placeName: "テスト食堂", photoCount: 1)
    }

    @Test func aSentMealIsRemovedWithItsPhotos() throws {
        let sent = Sent()
        let (outbox, files) = try makeOutbox(sent)
        start(outbox)
        let item = meal()
        let id = item.clientRequestId
        try outbox.add(item, photos: [Data([0xff, 0xd8, 0xff])])
        #expect(sent.requests.count == 1)
        #expect(sent.requests[0].0.httpMethod == "POST")
        var days: [String] = []
        outbox.onSent = { day, _ in days.append(day) }
        outbox.finish(id, .sent(day: "2026-01-01"))
        #expect(outbox.items.isEmpty)
        #expect(days == ["2026-01-01"])
        #expect(!FileManager.default.fileExists(atPath: files.directory(id).path()))
    }

    @Test func aRetryKeepsTheSameRequestIdAndStopsAtTheLimit() throws {
        let sent = Sent()
        let (outbox, _) = try makeOutbox(sent)
        start(outbox)
        let item = meal()
        let id = item.clientRequestId
        try outbox.add(item, photos: [Data([1])])
        outbox.finish(id, .retry("x"))
        #expect(outbox.items[0].stateValue == .queued)
        outbox.flush()
        #expect(sent.requests.count == 1, "待ち時間の前は送らない")
        outbox.flush(ignoringDelay: true)
        #expect(sent.requests.map(\.2) == [id, id])
        for _ in 0..<RetryPolicy.maxAttempts { outbox.finish(id, .retry("x")) }
        #expect(outbox.items[0].stateValue == .failed)
        outbox.flush(ignoringDelay: true)
        #expect(sent.requests.count == 2, "上限の後は自動で送らない")
    }

    @Test func aRefusedTokenStopsEverySend() throws {
        let sent = Sent()
        let (outbox, _) = try makeOutbox(sent)
        start(outbox)
        let first = meal()
        try outbox.add(first, photos: [Data([1])])
        outbox.finish(first.clientRequestId, .unauthorized)
        try outbox.add(meal(), photos: [Data([1])])
        #expect(outbox.isBlocked)
        #expect(sent.requests.count == 1)
        outbox.unblock()
        #expect(sent.requests.count == 3)
    }

    @Test func outcomes() {
        func outcome(_ status: Int?, _ body: String, redirected: Bool = false, error: String? = nil) -> UploadOutcome {
            .classify(status: status, body: Data(body.utf8), redirected: redirected, error: error)
        }
        let saved = #"{"id":"a","day":"2026-01-01","status":"pending"}"#
        #expect(outcome(201, saved) == .sent(day: "2026-01-01", pendingId: "a"))
        #expect(outcome(200, #"{"id":"a","day":"2026-01-01","status":"confirmed"}"#) == .sent(day: "2026-01-01"))
        #expect(outcome(200, "<html>login</html>") == .retry("応答を読めませんでした"))
        #expect(outcome(200, saved, redirected: true) == .unauthorized)
        #expect(outcome(403, "") == .unauthorized)
        #expect(outcome(413, #"{"error":"大きすぎます"}"#) == .rejected("大きすぎます"))
        #expect(outcome(500, "") == .retry("サーバーのエラー（500）"))
        #expect(outcome(nil, "", error: "圏外") == .retry("圏外"))
        #expect(RetryPolicy.delay(afterAttempt: 1) == 30)
        #expect(RetryPolicy.delay(afterAttempt: 5) == 3600)
        #expect(RetryPolicy.delay(afterAttempt: RetryPolicy.maxAttempts) == nil)
    }

    @Test func theFormCarriesTheFieldsAndHomeSendsNoPlace() throws {
        let date = try Date.ISO8601FormatStyle().parse("2026-01-01T05:10:00Z")
        let home = OutboxMeal(eatenAt: date, mealType: .dinner, placeKind: .home, placeName: "x", photoCount: 1)
        var form = home.multipart(photos: [Data("JPEG".utf8)], boundary: "b")
        let text = String(decoding: form.finish(), as: UTF8.self)
        #expect(text.contains("name=\"clientRequestId\"\r\n\r\n\(home.clientRequestId.uuidString.lowercased())\r\n"))
        #expect(text.contains("name=\"eatenAt\"\r\n\r\n2026-01-01T12:10:00+07:00\r\n"))
        #expect(text.contains("name=\"placeName\"\r\n\r\n\r\n"))
        #expect(!text.contains("placeLat"))
        #expect(text.contains("name=\"photo\"; filename=\"0.jpg\""))
        #expect(text.hasSuffix("--b--\r\n"))
    }

    @Test func mealTypeBoundaries() throws {
        let expected: [(String, MealType)] = [("04:59", .dinner), ("05:00", .breakfast), ("09:59", .breakfast), ("10:00", .lunch),
                                              ("14:59", .lunch), ("15:00", .snack), ("16:59", .snack), ("17:00", .dinner)]
        for (time, type) in expected {
            let date = try Date.ISO8601FormatStyle().parse("2026-01-01T\(time):00+07:00")
            #expect(MealClock.defaultMealType(at: date) == type, "\(time)")
        }
    }

    @Test func photosAreShrunkAndLoseTheirLocation() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        let source = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(source, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(big.cgImage), [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:01:01 12:10:00", kCGImagePropertyExifOffsetTimeOriginal: "+07:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 10.5, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 20.5, kCGImagePropertyGPSLongitudeRef: "E"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let output = try #require(PhotoProcessor.process(source as Data))
        #expect(output.takenAt.map(MealClock.iso) == "2026-01-01T12:10:00+07:00")
        #expect(output.jpeg.count <= PhotoProcessor.maxBytes)
        let result = try #require(CGImageSourceCreateWithData(output.jpeg as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(result, 0, nil) as? [CFString: Any])
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 1568)
        #expect(properties[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func theNextRebuildIsFiveDaysAfterTheLastSuccess() {
        let success = Date(timeIntervalSince1970: 0)
        let status = RebuildStatus(lastRebuildSuccessAt: success, lastRebuildResult: "success", rebuildIntervalDays: 5)
        #expect(status.nextRunAt == Date(timeIntervalSince1970: 5 * 86400))
        #expect(DeviceSchedule.days(until: Date(timeIntervalSince1970: 5 * 86400), now: Date(timeIntervalSince1970: 3600)) == 4)
        #expect(DeviceSchedule.days(until: success, now: Date(timeIntervalSince1970: 86400)) == 0)
    }

    @Test func theMapURLIsTakenOutOfSharedText() {
        #expect(PlaceURL.extract("テスト食堂\nhttps://maps.example.com/abc") == "https://maps.example.com/abc")
        #expect(PlaceURL.extract("テスト食堂") == nil)
        #expect(PlaceURL.extract("https://example.com/" + String(repeating: "a", count: 500)) == nil)
    }

    @Test func xmpDatesAreRead() {
        #expect(PhotoProcessor.xmpDate("2026-01-01T12:10:00+07:00").map(MealClock.iso) == "2026-01-01T12:10:00+07:00")
        #expect(PhotoProcessor.xmpDate("x") == nil)
    }

    @Test func pickedItemsAreSentInTheSameShapeAsTheWeb() {
        let food = PickedItem(source: .food(code: "T01"), name: "テスト食品", grams: 120, per100: ["kcal": 150])
        let past = PickedItem(source: .past(itemId: "a"), name: "前の料理", grams: 50, per100: [:])
        #expect(PickedItem.json([food], menu: true) == #"[{"foodCode":"T01","grams":120,"label":"テスト食品"}]"#)
        #expect(PickedItem.json([past, food], menu: false) == #"[{"grams":50,"itemId":"a","kind":"past","label":"前の料理"},{"foodCode":"T01","grams":120,"kind":"food","label":"テスト食品"}]"#)
        #expect(food.value("kcal") == 180)
        let meal = OutboxMeal(eatenAt: .now, mealType: .dinner, placeKind: .home)
        meal.itemsField = "menuItems"
        meal.itemsJSON = PickedItem.json([food], menu: true)
        var form = meal.multipart(photos: [], boundary: "b")
        #expect(String(decoding: form.finish(), as: UTF8.self).contains("name=\"menuItems\""))
    }

    @Test func foodSearchIgnoresKanaAndWidth() {
        let foods = [FoodDTO(code: "1", name: "ぶた　ばら　脂身つき", source: "mext", per100: [:]),
                     FoodDTO(code: "2", name: "ブタ丼のたれ", source: "custom", per100: [:]),
                     FoodDTO(code: "3", name: "鶏卵", source: "mext", per100: [:])]
        #expect(FoodCatalog.search("ブタ", in: foods).map(\.code) == ["2", "1"])
        #expect(FoodCatalog.search("ぶた ばら", in: foods).map(\.code) == ["1"])
        #expect(FoodCatalog.search("", in: foods).isEmpty)
    }

    @Test func aPastDayStartsAtTheUsualHourOfThatMeal() {
        let now = MealClock.date(of: "2026-01-05")!
        let request = RecordRequest(method: .menu, mealType: .dinner, day: "2026-01-01")
        #expect(MealClock.iso(request.initialDate(now: now)) == "2026-01-01T19:00:00+07:00")
        #expect(RecordRequest(method: .menu, mealType: .dinner, day: "2026-01-05").initialDate(now: now) == now)
    }

    @Test func savingKeepsTheFieldsTheAppDoesNotEdit() throws {
        let json = #"{"id":"i","name":"テスト料理","grams":100,"source":"estimate","confidence":0.5,"per100":{"kcal":150},"hasExtra":false,"ingredients":[{"label":"a","grams":100,"foodCode":null}],"detail":{"eatenRatio":0.5,"flags":["x"]}}"#
        var item = EditItem(try JSONDecoder().decode(MealItemDTO.self, from: Data(json.utf8)))
        item.setGrams(100)
        #expect(item.source == "estimate")
        item.setGrams(50)
        #expect(item.source == "manual")
        #expect(item.value("kcal") == 75)
        let update = MealUpdate(confirm: true, eatenAt: .now, mealType: .dinner, placeKind: .home, placeName: "x", placeUrl: "y", note: "", items: [item])
        #expect(update.placeName.isEmpty && update.placeUrl.isEmpty)
        let sent = String(decoding: try JSONEncoder().encode(update), as: UTF8.self)
        #expect(sent.contains(#""eatenRatio":0.5"#))
        #expect(sent.contains(#""extraUnknown":true"#))
        #expect(sent.contains(#""foodCode":null"#))
    }

    @Test func finishedAnalysesAreCountedAndForgotten() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let watch = AnalysisWatch(defaults: defaults)
        let start = Date(timeIntervalSince1970: 0)
        watch.add(["a", "b", "c"], now: start)
        let asked = watch.ids(now: start)
        let result = watch.settle(asked: asked, statuses: [MealStatusDTO(id: "a", status: .ready), MealStatusDTO(id: "b", status: .analyzing)])
        #expect(result.finished == ["a"])
        #expect(result.changed)
        #expect(watch.ids(now: start) == ["b"])
        #expect(watch.ids(now: start.addingTimeInterval(AnalysisWatch.lifetime)).isEmpty)
    }

    @Test func aChosenItemImageComesBeforeTheFirstPhoto() throws {
        func picture(_ extra: String) throws -> Picture? {
            let json = #"{"itemId":"i","name":"テスト飲料","grams":2,"per100":{},"count":1\#(extra)}"#
            return try JSONDecoder().decode(HistoryItemDTO.self, from: Data(json.utf8)).picture
        }
        #expect(try picture("") == nil)
        #expect(try picture(#","photoId":"p""#) == .photo("p"))
        #expect(try picture(#","photoId":"p","imageId":"m""#) == .item("m"))
        #expect(Picture.item("m").path == "api/meals/item-images/m")
    }

    @Test func aHistoryItemCarriesThePlaceOfTheLastRecord() throws {
        func place(_ extra: String) throws -> PlaceValue? {
            let json = #"{"itemId":"i","name":"テスト飲料","grams":2,"per100":{},"count":1\#(extra)}"#
            return try JSONDecoder().decode(HistoryItemDTO.self, from: Data(json.utf8)).place
        }
        #expect(try place("") == nil)
        #expect(try place(#","placeKind":"home","placeName":"""#) == PlaceValue(kind: .home))
        #expect(try place(#","placeKind":"out","placeName":"テスト食堂""#) == PlaceValue(kind: .out, name: "テスト食堂"))
    }
}
