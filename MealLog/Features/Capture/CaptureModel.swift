import Observation
import Photos
import SwiftUI

struct CapturedPhoto: Identifiable {
    let id = UUID()
    var output: PhotoProcessor.Output
    var thumbnail: UIImage
    /// カメラで撮った（写真から選んだものは、ライブラリに保存し直さない）
    var fromCamera: Bool
}

/// 1回の記録の下書き
@MainActor @Observable
final class CaptureModel {
    static let maxPhotos = 4
    static let saveToLibraryKey = "capture.saveToLibrary"

    var photos: [CapturedPhoto] = []
    var message: String?
    var isFull: Bool { photos.count >= Self.maxPhotos }

    /// libraryDate は写真アプリが持っている日時。ファイルに撮影時刻が無い画像（決済の控えなど）で使う
    func add(_ data: Data, fromCamera: Bool, libraryDate: Date? = nil) {
        guard !isFull else { return }
        guard var output = PhotoProcessor.process(data), let image = UIImage(data: output.jpeg) else {
            message = "写真を読めませんでした"
            return
        }
        output.takenAt = output.takenAt ?? libraryDate
        photos.append(CapturedPhoto(output: output, thumbnail: image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image, fromCamera: fromCamera))
        if fromCamera, UserDefaults.standard.object(forKey: Self.saveToLibraryKey) as? Bool ?? true {
            // 元の写真を保存する（端末のアプリのデータが消えても、撮り直さず記録できる）
            Task.detached {
                guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return }
                try? await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
            }
        }
    }
}

/// 写真アプリの日時。読み取りの許可が無い（または、その画像が許可の範囲に無い）ときは nil
enum LibraryDate {
    static func of(_ identifiers: [String]) async -> [String: Date] {
        guard !identifiers.isEmpty else { return [:] }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { return [:] }
        var dates: [String: Date] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
            dates[asset.localIdentifier] = asset.creationDate
        }
        return dates
    }
}
