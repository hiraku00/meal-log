import Foundation
import SwiftData
import Testing
@testable import MealLog

/// 記録が意図せず変わる・止まるのを防ぐ（総点検 2027-01-02）
@MainActor
struct RecordSafetyTests {
    private func meal(_ updatedAt: String, status: String = "ready", photo: String = "p1", note: String = "") throws -> MealDTO {
        let json = #"{"id":"m","eatenAt":"2026-01-01T05:10:00.000Z","day":"2026-01-01","mealType":"lunch","placeName":"","status":"\#(status)","error":"","note":"\#(note)","photoIds":["\#(photo)"],"items":[],"totals":{},"updatedAt":"\#(updatedAt)"}"#
        return try JSONDecoder().decode(MealDTO.self, from: Data(json.utf8))
    }

    @Test func aRefreshWhileEditingKeepsTheOpenedTime() throws {
        var opened = OpenedMeal(try meal("t1"))
        opened.sync(with: try meal("t2", status: "confirmed"), isEditing: true)
        #expect(opened.meal.updatedAt == "t1", "新しい時刻にすると、ほかの画面の変更を黙って上書きする")
        #expect(opened.generation == 0)
        opened.sync(with: try meal("t2"), isEditing: false)
        #expect(opened.meal.updatedAt == "t2")
        #expect(opened.generation == 1)
        opened.sync(with: try meal("t2"), isEditing: false)
        #expect(opened.generation == 1, "同じ内容では作り直さない")
    }

    @Test func ownPhotosMoveTheTimeWithoutResettingTheScreen() throws {
        var opened = OpenedMeal(try meal("t1"))
        opened.adoptPhotos(from: try meal("t2", photo: "p2"))
        #expect(opened.meal.updatedAt == "t2")
        #expect(opened.meal.photoIds == ["p2"])
        #expect(opened.generation == 0)
    }

    @Test func photosDoNotHideAChangeMadeElsewhere() throws {
        var opened = OpenedMeal(try meal("t1"))
        opened.adoptPhotos(from: try meal("t2", photo: "p2", note: "Web で直した"))
        #expect(opened.meal.photoIds == ["p2"])
        #expect(opened.meal.updatedAt == "t1", "保存のときに、ほかの画面の変更に気づけるようにする")
    }

    @Test func theModelMovesToTheNewDayOnlyWhenNothingIsOpen() {
        let model = AppModel()
        let today = model.day
        let tomorrow = Date.now.addingTimeInterval(86400)
        model.holdDay(true)
        model.followToday(now: tomorrow)
        #expect(model.day == today, "食事を開いているあいだは動かさない")
        model.holdDay(false)
        model.followToday(now: tomorrow)
        #expect(model.day == MealClock.day(of: tomorrow))
    }

    @Test func theDayFollowsTodayUnlessAPastDayWasChosen() {
        #expect(AppModel.dayToShow(showing: "2026-01-01", lastToday: "2026-01-01", today: "2026-01-02") == "2026-01-02")
        #expect(AppModel.dayToShow(showing: "2025-12-20", lastToday: "2026-01-01", today: "2026-01-02") == "2025-12-20")
        #expect(AppModel.dayToShow(showing: "2026-01-01", lastToday: "2026-01-01", today: "2026-01-01") == "2026-01-01")
    }

    private func makeOutbox(retryDelay: @escaping (Int) -> TimeInterval?, sent: @escaping (UUID) -> Void) throws -> (Outbox, OutboxFiles) {
        let container = try ModelContainer(for: OutboxMeal.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let files = OutboxFiles(root: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = Outbox(container: container, files: files, send: { sent($2) }, retryDelay: retryDelay)
        outbox.useCredentials { Credentials(baseURL: "https://example.com", clientId: "id", clientSecret: "secret") }
        return (outbox, files)
    }

    @Test func aFailedSendIsRetriedWithoutLeavingTheApp() async throws {
        var sent: [UUID] = []
        let (outbox, _) = try makeOutbox(retryDelay: { $0 < 2 ? 0.1 : nil }) { sent.append($0) }
        let item = OutboxMeal(eatenAt: .now, mealType: .lunch, placeKind: .home)
        let id = item.clientRequestId
        try outbox.add(item, photos: [])
        outbox.finish(id, .retry("x"))
        #expect(sent.count == 1)
        try await Task.sleep(for: .seconds(1))
        #expect(sent == [id, id])
        outbox.finish(id, .retry("x"))
        try await Task.sleep(for: .milliseconds(500))
        #expect(sent.count == 2, "上限の後は送らない")
    }

    @Test func aRejectedRecordCanBeFixedAndSentAgain() throws {
        var sent: [UUID] = []
        let (outbox, files) = try makeOutbox(retryDelay: { _ in nil }) { sent.append($0) }
        let item = OutboxMeal(eatenAt: .now, mealType: .lunch, placeKind: .out, placeName: "テスト食堂")
        item.itemsField = "pickedItems"
        item.itemsJSON = PickedItem.json((0...PickedItem.maxCount).map { PickedItem(source: .past(itemId: "i\($0)"), name: "料理\($0)", grams: 50, per100: [:]) }, menu: false)
        let id = item.clientRequestId
        try outbox.add(item, photos: [])
        #expect(!item.canFix)
        outbox.finish(id, .rejected("品目は30個までです。"))
        #expect(item.canFix)

        var fix = OutboxFix(item)
        #expect(fix.rows.first?.name == "料理0")
        #expect(fix.problem != nil)
        fix.rows.removeLast()
        fix.rows[0].grams = 75
        fix.note = "直した"
        #expect(fix.problem == nil)
        outbox.resend(item, with: fix)
        #expect(sent == [id, id], "同じ clientRequestId で送り直す")
        let body = String(decoding: try Data(contentsOf: files.body(id)), as: UTF8.self)
        #expect(body.contains(#"{"grams":75,"itemId":"i0","kind":"past","label":"料理0"}"#))
        #expect(!body.contains("i30"))
        #expect(body.contains("直した"))
    }

    @Test func aRecordThatMayHaveArrivedCannotBeChanged() {
        let item = OutboxMeal(eatenAt: .now, mealType: .lunch, placeKind: .home)
        item.stateValue = .failed
        item.attempts = RetryPolicy.maxAttempts
        #expect(!item.canFix, "届いていれば、直した分が黙って消える")
    }
}
