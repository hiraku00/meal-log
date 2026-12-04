import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 撮った・選んだ写真を、送れる形（長辺1568px・2MB以下の JPEG、EXIF なし）にする。DESIGN §9。
enum PhotoProcessor {
    static let maxPixel = 1568
    static let maxBytes = 2 * 1024 * 1024

    struct Output: Sendable {
        var jpeg: Data
        var takenAt: Date?
    }

    static func process(_ data: Data) -> Output? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
              ] as CFDictionary)
        else { return nil }
        var jpeg: Data?
        for quality in [0.82, 0.7, 0.6, 0.45] {
            jpeg = encode(image, quality: quality)
            if let jpeg, jpeg.count <= maxBytes { break }
        }
        guard let jpeg, jpeg.count <= maxBytes else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        return Output(jpeg: jpeg, takenAt: takenAt(properties) ?? xmpDate(source))
    }

    /// 画素だけを書き出すので、元の位置などの情報は付かない
    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    /// DateTimeOriginal と OffsetTimeOriginal。オフセットが無ければ端末のタイムゾーン
    static func takenAt(_ properties: [CFString: Any]) -> Date? {
        guard let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            return formatter.date(from: text + offset)
        }
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// EXIF が無い画像（スクリーンショットなど）は、XMP に作成日時があれば使う
    private static func xmpDate(_ source: CGImageSource) -> Date? {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let text = CGImageMetadataCopyStringValueWithPath(metadata, nil, "photoshop:DateCreated" as CFString) as String? else { return nil }
        return xmpDate(text)
    }

    static func xmpDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ssxxx", "yyyy-MM-dd'T'HH:mm:ss.SSSxxx", "yyyy-MM-dd'T'HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
