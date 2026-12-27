import Foundation
import Testing
@testable import MealLog

private final class Marker {}

struct MealLogTests {
    @Test func decodesADayAndCountsOnlyAnalyzedMeals() throws {
        let url = try #require(Bundle(for: Marker.self).url(forResource: "day", withExtension: "json"))
        let model = try JSONDecoder().decode(MealsModelDTO.self, from: Data(contentsOf: url))
        #expect(model.meals.count == 2)
        #expect(model.meals.total("kcal") == 150)
        #expect(model.body.latest?.weightKg == 60)
    }

    @Test func theDayIsDecidedInBangkok() throws {
        let date = try Date.ISO8601FormatStyle().parse("2026-01-01T17:00:00Z")
        #expect(MealClock.day(of: date) == "2026-01-02")
        #expect(MealClock.day(of: date.addingTimeInterval(-1)) == "2026-01-01")
        #expect(MealClock.shift("2026-03-01", by: -1) == "2026-02-28")
        #expect(MealClock.timeLabel("2026-01-01T05:10:00.000Z") == "12:10")
    }

    @Test func duringTheStayTimesAndDaysAreInJapan() throws {
        #expect(MealClock.timeLabel("2026-12-26T03:10:00.000Z") == "12:10")
        #expect(MealClock.day(of: try #require(MealClock.parse("2026-12-26T14:59:59Z"))) == "2026-12-26")
        #expect(MealClock.day(of: try #require(MealClock.parse("2026-12-26T15:00:00Z"))) == "2026-12-27")
        #expect(MealClock.iso(try #require(MealClock.parse("2026-12-26T03:10:00Z"))) == "2026-12-26T12:10:00+09:00")
        #expect(MealClock.defaultMealType(at: try #require(MealClock.parse("2026-12-26T01:00:00Z"))) == .lunch)
        // 25日の深夜（バンコク）の食事は、26日へ動かさない
        #expect(MealClock.day(of: try #require(MealClock.parse("2026-12-25T16:30:00Z"))) == "2026-12-25")
        #expect(MealClock.timeLabel("2026-12-25T16:30:00Z") == "23:30")
        // 境目をまたいで日を送っても、1日ずつ動く
        #expect(MealClock.shift("2026-12-25", by: 1) == "2026-12-26")
        #expect(MealClock.shift("2026-12-26", by: -1) == "2026-12-25")
    }

    @Test func afterTheLastDayItReturnsToBangkok() throws {
        let stays = [MealZone.Stay(from: "2026-12-26", to: "2027-01-10")]
        #expect(MealZone.zone(at: try #require(MealClock.parse("2027-01-10T14:59:59Z")), stays: stays) == MealZone.japan)
        #expect(MealZone.zone(at: try #require(MealClock.parse("2027-01-10T15:00:00Z")), stays: stays) == MealZone.bangkok)
        #expect(MealZone.zone(ofDay: "2027-01-10", stays: stays) == MealZone.japan)
        #expect(MealZone.zone(ofDay: "2027-01-11", stays: stays) == MealZone.bangkok)
    }

    @Test func onlyHTTPSCredentialsAreAccepted() {
        #expect(Credentials(baseURL: "http://example.com", clientId: "a", clientSecret: "b") == nil)
        #expect(Credentials(baseURL: "https://example.com", clientId: " ", clientSecret: "b") == nil)
        #expect(Credentials(baseURL: " https://example.com\n", clientId: "a", clientSecret: "b")?.baseURL.host() == "example.com")
    }

    @Test func requestsCarryTheTokenAndTheDate() throws {
        let credentials = try #require(Credentials(baseURL: "https://example.com", clientId: "id", clientSecret: "secret"))
        let request = APIClient(credentials: credentials).request(path: "api/meals", query: [URLQueryItem(name: "date", value: "2026-01-01")])
        #expect(request.url?.absoluteString == "https://example.com/api/meals?date=2026-01-01")
        #expect(request.value(forHTTPHeaderField: "CF-Access-Client-Id") == "id")
        #expect(request.value(forHTTPHeaderField: "CF-Access-Client-Secret") == "secret")
    }

    @Test func redirectsAndForbiddenMeanTheTokenIsWrong() {
        for status in [302, 401, 403] {
            #expect(throws: APIError.self) { try APIClient.check(status: status, data: Data()) }
        }
        #expect(throws: Never.self) { try APIClient.check(status: 200, data: Data()) }
    }

    @Test func readsTheExpirationFromAProfile() {
        let profile = Data("junk<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>ExpirationDate</key><date>2026-01-08T00:00:00Z</date></dict></plist>junk".utf8)
        #expect(ProvisioningInfo.expirationDate(in: profile) != nil)
        #expect(ProvisioningInfo.expirationDate(in: Data("junk".utf8)) == nil)
    }
}
