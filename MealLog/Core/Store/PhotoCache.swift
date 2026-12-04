import SwiftUI
import ImageIO

/// 写真は書き換わらないので、一度取ったらファイルから出す。一覧には端末で縮小して使う。
@MainActor
final class PhotoCache {
    static let shared = PhotoCache()
    private let directory = URL.cachesDirectory.appending(path: "Photos")
    private let thumbnails = NSCache<NSString, UIImage>()

    func thumbnail(id: String, client: APIClient) async -> UIImage? {
        if let image = thumbnails.object(forKey: id as NSString) { return image }
        let file = directory.appending(path: "\(id).jpg")
        var data = try? Data(contentsOf: file)
        if data == nil, let loaded = try? await client.photo(id: id) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? loaded.write(to: file, options: .atomic)
            data = loaded
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 240,
              ] as CFDictionary)
        else { return nil }
        let image = UIImage(cgImage: small)
        thumbnails.setObject(image, forKey: id as NSString)
        return image
    }

    func removeAll() {
        thumbnails.removeAllObjects()
        try? FileManager.default.removeItem(at: directory)
    }
}
