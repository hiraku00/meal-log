import Foundation
import Testing
@testable import MealLog

struct ExpiryNoticeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func itIsShownOnlyWhenTheRebuildIsLate() {
        let normal = now.addingTimeInterval(2 * 86400 + 60)
        #expect(DeviceSchedule.expiryNotice(expiration: normal, rebuild: nil, now: now) == nil, "Mac が入れ直す前のふだんの残り日数では出さない")
        #expect(DeviceSchedule.expiryNotice(expiration: nil, rebuild: nil, now: now) == nil)
        #expect(DeviceSchedule.expiryNotice(expiration: now.addingTimeInterval(86400), rebuild: nil, now: now) != nil)
    }

    @Test func itSaysWhyTheRebuildFailed() {
        let soon = now.addingTimeInterval(3600)
        let failed = DeviceSchedule.expiryNotice(expiration: soon, rebuild: RebuildStatus(lastRebuildResult: "build_failed"), now: now)
        #expect(failed?.contains("ビルドに失敗") == true)
        let fine = DeviceSchedule.expiryNotice(expiration: soon, rebuild: RebuildStatus(lastRebuildResult: "success"), now: now)
        #expect(fine?.contains("前回の結果") == false)
    }
}
