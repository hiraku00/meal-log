import SwiftUI
import ImageIO

/// サーバーにある画像。食事の写真か、品目の代表の画像。どちらも id の中身は書き換わらない。
enum Picture: Hashable, Sendable {
    case photo(String)
    case item(String)

    var path: String {
        switch self {
        case .photo(let id): "api/meals/photos/\(id)"
        case .item(let id): "api/meals/item-images/\(id)"
        }
    }

    var fileName: String {
        switch self {
        case .photo(let id): "\(id).jpg"
        case .item(let id): "item-\(id).jpg"
        }
    }
}

/// 一度取ったらファイルから出す。一覧には端末で縮小して使う。
@MainActor
final class PhotoCache {
    static let shared = PhotoCache()
    private let directory = URL.cachesDirectory.appending(path: "Photos")
    private let thumbnails = NSCache<NSString, UIImage>()

    /// 端末にある分（通信しない）
    func cached(_ picture: Picture) -> Data? {
        try? Data(contentsOf: directory.appending(path: picture.fileName))
    }

    func data(_ picture: Picture, client: APIClient) async -> Data? {
        if let data = cached(picture) { return data }
        guard let loaded = try? await client.picture(picture) else { return nil }
        store(loaded, for: picture)
        return loaded
    }

    func store(_ data: Data, for picture: Picture) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appending(path: picture.fileName), options: .atomic)
    }

    func thumbnail(_ picture: Picture, client: APIClient) async -> UIImage? {
        let key = picture.fileName as NSString
        if let image = thumbnails.object(forKey: key) { return image }
        guard let data = await data(picture, client: client), let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 240,
              ] as CFDictionary)
        else { return nil }
        let image = UIImage(cgImage: small)
        thumbnails.setObject(image, forKey: key)
        return image
    }

    /// 設計 §6.2: 200MB を超えたら古い順に消す（OS も消すが、それまで溜めない）
    nonisolated static let limitBytes = 200 * 1024 * 1024

    nonisolated static func pruneInBackground() {
        let directory = URL.cachesDirectory.appending(path: "Photos")
        Task.detached(priority: .background) { prune(directory, limit: limitBytes) }
    }

    nonisolated static func prune(_ directory: URL, limit: Int) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        let entries = files.compactMap { url -> (url: URL, size: Int, date: Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        for entry in entries.sorted(by: { $0.date < $1.date }) where total > limit {
            if (try? FileManager.default.removeItem(at: entry.url)) != nil { total -= entry.size }
        }
    }

    func removeAll() {
        thumbnails.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }
}
