import Foundation

/// 記録した食事の写真の、まだ反映していない変更。「保存」「確定」を押すまでサーバーは変えない。
struct PhotoEdits: Sendable, Equatable {
    var replaced: [String: Data] = [:]
    var removed: Set<String> = []
    var added: [Data] = []

    var isEmpty: Bool { replaced.isEmpty && removed.isEmpty && added.isEmpty }

    /// 反映した後の枚数
    func count(of photoIds: [String]) -> Int { photoIds.filter { !removed.contains($0) }.count + added.count }

    mutating func replace(_ id: String, with jpeg: Data) {
        removed.remove(id)
        replaced[id] = jpeg
    }

    mutating func remove(_ id: String) {
        replaced[id] = nil
        removed.insert(id)
    }

    mutating func keepOnly(_ id: String, of photoIds: [String]) {
        removed.remove(id)
        for other in photoIds where other != id { remove(other) }
        added = []
    }

    /// 消す → 差し替え → 足す の順に送る（足すときに枚数の上限に当たらないように）。
    /// 送れた分は消していくので、途中で失敗しても、もう一度押せば残りだけを送る。
    @MainActor
    mutating func apply(mealId: String, client: APIClient) async throws {
        for id in removed.sorted() {
            try await client.deletePhoto(mealId: mealId, photoId: id)
            removed.remove(id)
        }
        for (id, jpeg) in replaced {
            let new = try await client.putPhoto(mealId: mealId, jpeg: jpeg, replacing: id)
            // 送った画像は取り直さない
            PhotoCache.shared.store(jpeg, for: .photo(new))
            replaced[id] = nil
        }
        while let jpeg = added.first {
            let new = try await client.putPhoto(mealId: mealId, jpeg: jpeg, replacing: nil)
            PhotoCache.shared.store(jpeg, for: .photo(new))
            added.removeFirst()
        }
    }
}
