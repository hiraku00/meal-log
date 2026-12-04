import Foundation
import Observation
import SwiftData

/// 画面が共有する状態。通信は人の操作か、前に来たときだけ（ポーリングしない。DESIGN §7.3）。
@MainActor @Observable
final class AppModel {
    private(set) var credentials: Credentials?
    private(set) var day: String = MealClock.day(of: .now)
    private(set) var model: MealsModelDTO?
    private(set) var fetchedAt: Date?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var lastSuccessAt: Date?
    private(set) var serverAPIVersion: Int?

    let outbox: Outbox
    private let store = CredentialStore()
    private let cache = DayCache()

    init() {
        // 送信待ちは消してはいけないデータ。開けないときに作り直したりしない
        let container = try! ModelContainer(for: OutboxMeal.self)
        outbox = Outbox(container: container)
        credentials = store.load()
        showCached()
        outbox.start { [store] in store.load() }
        outbox.onSent = { [weak self] day in
            guard let self, day == self.day else { return }
            Task { await self.refresh() }
        }
    }

    var client: APIClient? { credentials.map(APIClient.init) }
    var needsAppUpdate: Bool { (serverAPIVersion ?? 0) > APIClient.supportedAPIVersion }

    func importConnectionFile() {
        if let imported = ConnectionImporter.importPending(into: store) { apply(imported) }
    }

    func save(_ new: Credentials) throws {
        try store.save(new)
        apply(new)
    }

    private func apply(_ new: Credentials) {
        // 接続先が変わったら、前の接続先のキャッシュは見せない
        if credentials?.baseURL != new.baseURL { clearCache() }
        credentials = new
        errorMessage = nil
        fetchedAt = nil
        outbox.unblock()
        Task { await refresh() }
    }

    func clearCache() {
        cache.removeAll()
        PhotoCache.shared.removeAll()
        model = nil
        fetchedAt = nil
    }

    func show(day newDay: String) {
        guard newDay != day else { return }
        day = newDay
        errorMessage = nil
        showCached()
        Task { await refreshIfStale(maxAge: 300) }
    }

    private func showCached() {
        let cached = cache.load(day: day)
        model = cached?.model
        fetchedAt = cached?.fetchedAt
    }

    func refreshIfStale(maxAge: TimeInterval = 60) async {
        if let fetchedAt, Date.now.timeIntervalSince(fetchedAt) < maxAge { return }
        await refresh()
    }

    /// 表示中の日を1回だけ取る。失敗しても自動で繰り返さない。
    func refresh() async {
        guard let client else { return }
        let target = day
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await client.day(target)
            cache.save(response.data, day: target)
            lastSuccessAt = .now
            serverAPIVersion = response.apiVersion
            guard target == day else { return }
            model = response.model
            fetchedAt = .now
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            guard target == day else { return }
            errorMessage = error.localizedDescription
        }
    }
}
