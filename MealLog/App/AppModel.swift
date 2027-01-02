import Foundation
import Observation
import SwiftData
import UIKit
import WidgetKit

/// 画面が共有する状態。通信は人の操作か、前に来たときだけ（ポーリングしない。DESIGN §7.3）。
@MainActor @Observable
final class AppModel {
    private(set) var credentials: Credentials?
    private(set) var day: String = MealClock.day(of: .now)
    /// 最後に確かめた「今日」
    @ObservationIgnored private var knownToday = MealClock.day(of: .now)
    @ObservationIgnored private var holdsDay = false
    private(set) var model: MealsModelDTO?
    private(set) var fetchedAt: Date?
    /// 食事の詳細を開いている数。開いているあいだは「撮る」を隠す
    var openDetails = 0
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var lastSuccessAt: Date?
    private(set) var serverAPIVersion: Int?
    /// 送信待ちの保存先を開けなかった（いまの送信待ちは、アプリを閉じると消える）
    private(set) var outboxStoreFailed = false

    let outbox: Outbox
    let watch = AnalysisWatch()
    let deletion = UndoableDelete()
    /// 体重・目標・メニューなどを変えたら増やす（推移を取り直す）
    private(set) var dataVersion = 0
    private var statsCache: [String: (stats: StatsDTO, at: Date)] = [:]
    /// 前に来ているあいだの状態確認は、1回につき最大15分
    private var polling: Task<Void, Never>?
    private let store = CredentialStore()
    private let cache = DayCache()
    /// 取り直しの番号。古い応答で、新しい応答を上書きしない
    private var refreshSeq = 0
    private var latestSeq: [String: Int] = [:]
    private var activeRefreshes = 0
    /// 走っている取り直し（同じ日の「古ければ取る」は、これを待つ）
    private var inflight: (day: String, seq: Int, task: Task<Void, Never>)?

    init() {
        // 送信待ちは消してはいけないデータ。開けないときも作り直さず（ファイルは残す）、
        // その回だけ端末のメモリで動かして画面で知らせる。起動のたびに落ちて使えなくなるよりよい。
        // OutboxMeal に項目を足すときは、必ず既定値を付ける（前の版の送信待ちを読めるように）
        let container: ModelContainer
        do {
            container = try ModelContainer(for: OutboxMeal.self)
        } catch {
            container = try! ModelContainer(for: OutboxMeal.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            outboxStoreFailed = true
        }
        outbox = Outbox(container: container)
        PhotoCache.pruneInBackground()
        credentials = store.load()
        showCached()
        outbox.start { [store] in store.load() }
        deletion.perform = { [weak self] id in await self?.delete(id) ?? false }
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

    /// 取り消しの時間が過ぎた食事を消す。送れなければ画面に戻してエラーを出す
    private func delete(_ id: String) async -> Bool {
        guard let client else { return false }
        let background = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(background) }
        do {
            try await client.deleteMeal(id: id)
            statsCache = [:]
            dataVersion += 1
            await refresh()
            return true
        } catch {
            errorMessage = "消せませんでした: \(error.localizedDescription)"
            return false
        }
    }

    /// 今日の記録を取れたら、ウィジェットの数字も置き換える
    private func updateWidget(_ day: MealsModelDTO) {
        guard day.day == MealClock.day(of: .now) else { return }
        let goal = Targets.daily(day.target, on: day.day)[.kcal]?.value ?? 0
        WidgetSnapshot.save(WidgetSnapshot(day: day.day, eaten: visible(day.meals).total("kcal"), goal: goal, updatedAt: .now))
        WidgetCenter.shared.reloadAllTimelines()
    }

    func visible(_ meals: [MealDTO]) -> [MealDTO] { meals.filter { !deletion.hidden.contains($0.id) } }

    /// ほかの日にも効く変更のあと。日ごとのキャッシュを捨てて、表示中の日を取り直す
    func reloadAll() async {
        cache.removeAll()
        statsCache = [:]
        dataVersion += 1
        await refresh()
    }

    func cachedStats(from: String, to: String) -> StatsDTO? {
        guard let entry = statsCache["\(from)|\(to)"], Date.now.timeIntervalSince(entry.at) < 600 else { return nil }
        return entry.stats
    }

    func cache(_ stats: StatsDTO, from: String, to: String) {
        statsCache["\(from)|\(to)"] = (stats, .now)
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
        WidgetSnapshot.save(nil)
        WidgetCenter.shared.reloadAllTimelines()
        statsCache = [:]
        dataVersion += 1
    }

    func meal(id: String) -> MealDTO? {
        model.flatMap { ($0.meals + $0.inbox).first { $0.id == id } }
    }

    /// 食事の詳細や体重を開いているあいだは、日を動かさない（開いているものが別の日のものになる）
    func holdDay(_ hold: Bool) {
        holdsDay = hold
        followToday()
    }

    /// 今日を見ていたまま日付が変わったら、新しい今日へ移る（前の日に記録してしまわないように）。
    /// 人が選んだ過去の日は動かさない
    func followToday(now: Date = .now) {
        guard !holdsDay else { return }
        let today = MealClock.day(of: now)
        let next = Self.dayToShow(showing: day, lastToday: knownToday, today: today)
        knownToday = today
        show(day: next)
    }

    nonisolated static func dayToShow(showing: String, lastToday: String, today: String) -> String {
        showing == lastToday ? today : showing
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
        // いま取っている途中なら、もう1回は送らずに、それを待つ
        if let inflight, inflight.day == day {
            await inflight.task.value
            return
        }
        await refresh()
    }

    /// 表示中の日を1回だけ取る。失敗しても自動で繰り返さない。
    /// 変えた後に呼ばれることがあるので、走っている取り直しがあっても、待たずに新しく取る
    func refresh() async {
        guard let client else { return }
        let target = day
        refreshSeq += 1
        let seq = refreshSeq
        latestSeq[target] = seq
        let task = Task { await fetch(target, seq: seq, client: client) }
        inflight = (target, seq, task)
        // 呼んだ側が取り消したら（引っぱって更新の画面を離れたなど）、通信も止める
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if inflight?.seq == seq { inflight = nil }
    }

    private func fetch(_ target: String, seq: Int, client: APIClient) async {
        activeRefreshes += 1
        isLoading = true
        defer {
            activeRefreshes -= 1
            isLoading = activeRefreshes > 0
        }
        do {
            let response = try await client.day(target)
            // 同じ日を後から取り直していれば、そちらに任せる（古い応答で上書きしない）
            guard latestSeq[target] == seq else { return }
            cache.save(response.data, day: target)
            lastSuccessAt = .now
            serverAPIVersion = response.apiVersion
            guard target == day else { return }
            model = response.model
            fetchedAt = .now
            errorMessage = nil
            updateWidget(response.model)
            watch.add(response.model.inbox.filter { $0.status == .pending || $0.status == .analyzing }.map(\.id))
            startPolling()
        } catch is CancellationError {
        } catch {
            guard latestSeq[target] == seq, target == day else { return }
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
        if notify, !result.finished.isEmpty { await AnalysisWatch.notify(finished: result.finished) }
        return result.changed
    }
}
