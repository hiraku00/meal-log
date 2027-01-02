import Foundation
import Network
import Observation
import SwiftData

/// 送信待ちを持ち、送る。自動で送り直すのは、失敗から決まった時間の後（RetryPolicy。回数の上限あり）・前に来たとき・ネットワークが戻ったとき・OS の定期起動。
@MainActor @Observable
final class Outbox {
    private(set) var items: [OutboxMeal] = []
    /// 接続情報が断られた。直すまで送らない
    private(set) var isBlocked = false
    /// ネットワークにつながっていない（画面の帯に出す）
    private(set) var isOffline = false
    /// 送れた日（画面が取り直す）
    var onSent: (_ day: String, _ pendingId: String?) -> Void = { _, _ in }

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let files: OutboxFiles
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private let send: (URLRequest, URL, UUID) -> Void
    @ObservationIgnored private var credentials: () -> Credentials? = { nil }
    @ObservationIgnored private var wasOffline = false
    @ObservationIgnored private let retryDelay: (Int) -> TimeInterval?
    @ObservationIgnored private var retryTimer: Task<Void, Never>?

    init(container: ModelContainer, files: OutboxFiles = OutboxFiles(),
         send: @escaping (URLRequest, URL, UUID) -> Void = { UploadService.shared.upload($0, file: $1, id: $2) },
         retryDelay: @escaping (Int) -> TimeInterval? = RetryPolicy.delay(afterAttempt:)) {
        context = ModelContext(container)
        self.files = files
        self.retryDelay = retryDelay
        self.send = send
        reload()
    }

    func useCredentials(_ credentials: @escaping () -> Credentials?) {
        self.credentials = credentials
    }

    func start(credentials: @escaping () -> Credentials?) {
        useCredentials(credentials)
        UploadService.shared.start { [weak self] id, outcome in self?.finish(id, outcome) }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(online: online) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    private func networkChanged(online: Bool) {
        if online, wasOffline { flush(ignoringDelay: true) }
        wasOffline = !online
        isOffline = !online
    }

    private func reload() {
        items = (try? context.fetch(FetchDescriptor<OutboxMeal>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    private func commit() {
        try? context.save()
        reload()
        scheduleRetry()
    }

    /// いちばん早い再送の時刻に1回だけ起きる。時刻の来ているもの（接続情報が無くて送れないなど）は待たない（空回りしない）
    private func scheduleRetry() {
        retryTimer?.cancel()
        retryTimer = nil
        guard !isBlocked, let next = items.filter({ $0.stateValue == .queued && $0.nextAttemptAt > .now }).map(\.nextAttemptAt).min() else { return }
        retryTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow) + 0.1)) } catch { return }
            self?.flush()
        }
    }

    /// 写真とレコードを保存してから送り始める。保存できなければ投げる（画面は閉じない）
    func add(_ meal: OutboxMeal, photos: [Data]) throws {
        try files.save(photos, id: meal.clientRequestId)
        context.insert(meal)
        do {
            try context.save()
        } catch {
            context.delete(meal)
            files.remove(meal.clientRequestId)
            throw error
        }
        reload()
        flush()
    }

    /// 送信中のまま、OS 側に送信が残っていないものを待ちに戻して送る
    func resume() async {
        // 待っている間に始まった送信は対象にしない（同じ記録を二重に送らない）
        let before = Set(items.filter { $0.stateValue == .uploading }.map(\.clientRequestId))
        let active = await UploadService.shared.activeIds()
        for item in items where item.stateValue == .uploading && before.contains(item.clientRequestId) && !active.contains(item.clientRequestId) {
            item.stateValue = .queued
        }
        commit()
        flush()
    }

    func flush(ignoringDelay: Bool = false) {
        guard !isBlocked, let credentials = credentials() else { return }
        for item in items where item.stateValue == .queued && (ignoringDelay || item.nextAttemptAt <= .now) {
            start(item, credentials: credentials)
        }
        commit()
    }

    private func start(_ item: OutboxMeal, credentials: Credentials) {
        let id = item.clientRequestId
        do {
            let photos = try (0..<item.photoCount).map { try Data(contentsOf: files.photo(id, $0)) }
            var form = item.multipart(photos: photos)
            let body = form.finish()
            try body.write(to: files.body(id), options: .atomic)
            var request = APIClient(credentials: credentials).request(path: "api/meals")
            request.httpMethod = "POST"
            request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
            item.stateValue = .uploading
            send(request, files.body(id), id)
        } catch {
            item.stateValue = .failed
            item.lastError = "写真を読めませんでした"
        }
    }

    func finish(_ id: UUID, _ outcome: UploadOutcome) {
        guard let item = items.first(where: { $0.clientRequestId == id }) else { return }
        switch outcome {
        case .sent(let day, let pendingId):
            context.delete(item)
            commit()
            files.remove(id)
            onSent(day, pendingId)
            return
        case .rejected(let message):
            item.stateValue = .failed
            item.lastError = message
        case .unauthorized:
            isBlocked = true
            item.stateValue = .queued
            item.lastError = "接続できません（トークンを確認してください）"
        case .retry(let message):
            item.attempts += 1
            item.lastError = message
            if let delay = retryDelay(item.attempts) {
                item.stateValue = .queued
                item.nextAttemptAt = .now.addingTimeInterval(delay)
            } else {
                item.stateValue = .failed
            }
        }
        commit()
    }

    /// 人が「再送」を押した
    func retry(_ item: OutboxMeal) {
        isBlocked = false
        item.attempts = 0
        item.stateValue = .queued
        item.nextAttemptAt = .now
        commit()
        flush()
    }

    /// サーバーが断った記録を、直して送り直す
    func resend(_ item: OutboxMeal, with fix: OutboxFix) {
        fix.apply(to: item)
        retry(item)
    }

    /// 接続情報を入れ直した
    func unblock() {
        isBlocked = false
        flush(ignoringDelay: true)
    }

    /// 人が消すと決めた（元に戻せない）
    func discard(_ item: OutboxMeal) {
        let id = item.clientRequestId
        context.delete(item)
        commit()
        files.remove(id)
    }

    func thumbnailFile(_ item: OutboxMeal) -> URL? {
        item.photoCount > 0 ? files.photo(item.clientRequestId, 0) : nil
    }
}
