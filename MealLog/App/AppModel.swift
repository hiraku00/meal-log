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
    let watch = AnalysisWatch()
    /// 前に来ているあいだの状態確認は、1回につき最大15分
    private var polling: Task<Void, Never>?
    private let store = CredentialStore()
    private let cache = DayCache()

    init() {
        // 送信待ちは消してはいけないデータ。開けないときに作り直したりしない
        let container = try! ModelContainer(for: OutboxMeal.self)
        outbox = Outbox(container: container)
        credentials = store.load()
        showCached()
        outbox.start { [store] in store.load() }
        outbox.onSent = { [weak self] day, pendingId in
            guard let self else { return }
            if let pendingId {
                watch.add([pendingId])
                AnalysisWatch.requestPermission()
                startPolling()
            }
            guard day == self.day else { return }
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
            watch.add(response.model.inbox.filter { $0.status == .pending || $0.status == .analyzing }.map(\.id))
            startPolling()
        } catch is CancellationError {
        } catch {
            guard target == day else { return }
            errorMessage = error.localizedDescription
        }
    }

    /// 解析待ちがあるときだけ、60秒ごとに最大15回
    func startPolling() {
        guard polling == nil, !watch.ids().isEmpty else { return }
        polling = Task { [weak self] in
            for _ in 0..<15 {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { return }
                guard let self, !self.watch.ids().isEmpty else { break }
                if await self.checkAnalysis(notify: false) { await self.refresh() }
            }
            self?.polling = nil
        }
    }

    func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    /// 状態を1回聞く。変わったら true
    @discardableResult
    func checkAnalysis(notify: Bool) async -> Bool {
        let ids = watch.ids()
        guard !ids.isEmpty, let client, let statuses = try? await client.statuses(ids: ids) else { return false }
        let result = watch.settle(asked: ids, statuses: statuses)
        if notify, result.finished > 0 { await AnalysisWatch.notify(finished: result.finished) }
        return result.changed
    }
}
