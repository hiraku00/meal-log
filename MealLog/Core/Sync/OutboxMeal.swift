import Foundation
import SwiftData

enum OutboxState: String {
    case queued, uploading, failed
}

/// 送信待ちの食事。送れたら消す。ここだけが、サーバーにまだ無いデータ。
@Model final class OutboxMeal {
    @Attribute(.unique) var clientRequestId: UUID
    var createdAt: Date
    var eatenAt: Date
    var mealType: String
    var placeKind: String
    var placeName: String
    var placeURL: String
    var note: String
    var photoCount: Int
    var photoTakenAt: [String]
    /// 解析を通さない記録の品目。フィールド名（menuItems / pickedItems）と JSON。写真の記録は空。
    /// 既定値は、前の版の送信待ちを読めるようにするため
    var itemsField: String = ""
    var itemsJSON: String = ""
    var menuId: String = ""
    var state: String
    var attempts: Int
    var lastError: String
    var nextAttemptAt: Date

    init(clientRequestId: UUID = UUID(), eatenAt: Date, mealType: MealType, placeKind: PlaceKind, placeName: String = "", placeURL: String = "",
         note: String = "", photoCount: Int = 0, photoTakenAt: [String] = []) {
        self.clientRequestId = clientRequestId
        self.createdAt = .now
        self.eatenAt = eatenAt
        self.mealType = mealType.rawValue
        self.placeKind = placeKind.rawValue
        // 家のときは場所の情報を持たない（送らない）
        self.placeName = placeKind == .out ? placeName : ""
        self.placeURL = placeKind == .out ? placeURL : ""
        self.note = note
        self.photoCount = photoCount
        self.photoTakenAt = photoTakenAt
        self.state = OutboxState.queued.rawValue
        self.attempts = 0
        self.lastError = ""
        self.nextAttemptAt = .now
    }

    var stateValue: OutboxState {
        get { OutboxState(rawValue: state) ?? .queued }
        set { state = newValue.rawValue }
    }
}

/// 送る写真の置き場所（Application Support/Outbox/<clientRequestId>/<n>.jpg）
struct OutboxFiles {
    var root = URL.applicationSupportDirectory.appending(path: "Outbox")

    func directory(_ id: UUID) -> URL { root.appending(path: id.uuidString) }
    func photo(_ id: UUID, _ index: Int) -> URL { directory(id).appending(path: "\(index).jpg") }
    func body(_ id: UUID) -> URL { directory(id).appending(path: "body.multipart") }

    func save(_ photos: [Data], id: UUID) throws {
        try FileManager.default.createDirectory(at: directory(id), withIntermediateDirectories: true)
        for (index, data) in photos.enumerated() { try data.write(to: photo(id, index), options: .atomic) }
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: directory(id))
    }
}
