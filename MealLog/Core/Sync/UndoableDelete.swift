import Foundation
import Observation

/// 消すのを少し待ってから送る（DESIGN §8.3）。サーバーに復元の API は無いので、待っているあいだだけ取り消せる。
/// 送る前にアプリが終了したら、食事は残る。
@MainActor @Observable
final class UndoableDelete {
    private(set) var pending: String?
    /// 画面に出さない id（取り消すか、送れなかったときに戻す）
    private(set) var hidden: Set<String> = []
    private var timer: Task<Void, Never>?
    private let delay: Duration
    var perform: (String) async -> Bool = { _ in false }

    init(delay: Duration = .seconds(5)) { self.delay = delay }

    func request(_ id: String) {
        commitNow()
        pending = id
        hidden.insert(id)
        timer = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.commitNow() }
        }
    }

    func undo() {
        timer?.cancel()
        if let pending { hidden.remove(pending) }
        pending = nil
    }

    func commitNow() {
        timer?.cancel()
        guard let id = pending else { return }
        pending = nil
        Task {
            if await !perform(id) { hidden.remove(id) }
        }
    }
}
