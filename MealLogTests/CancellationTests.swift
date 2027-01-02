import Foundation
import Testing
@testable import MealLog

struct CancellationTests {
    @Test func aStoppedRequestIsACancellationNotAnError() async {
        let client = APIClient(credentials: Credentials(baseURL: "https://localhost:9", clientId: "id", clientSecret: "secret")!)
        let task = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await client.day("2026-01-01")
                return false
            } catch {
                return error is CancellationError
            }
        }
        #expect(await task.value, "画面を離れただけで、英語の「cancelled」を出さない")
    }
}
