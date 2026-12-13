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
    /// 縮小している途中の枚数（縮小は画面の処理とは別の所で行う）
    private(set) var processing = 0
    /// 写真アプリから読み込んでいる途中の枚数（iCloud にしか無い写真は時間がかかる）
    var loading = 0
    var isFull: Bool { photos.count + processing >= Self.maxPhotos }
    var isBusy: Bool { processing > 0 || loading > 0 }

    /// libraryDate は写真アプリが持っている日時。ファイルに撮影時刻が無い画像（決済の控えなど）で使う
    func add(_ data: Data, fromCamera: Bool, libraryDate: Date? = nil) async {
        guard !isFull else { return }
        processing += 1
        let prepared = await Task.detached(priority: .userInitiated) { () -> (PhotoProcessor.Output, UIImage)? in
            guard let output = PhotoProcessor.process(data), let image = UIImage(data: output.jpeg) else { return nil }
            return (output, image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image)
        }.value
        processing -= 1
        guard let prepared else {
            message = "写真を読めませんでした"
            return
        }
        var output = prepared.0
        output.takenAt = output.takenAt ?? libraryDate
        photos.append(CapturedPhoto(output: output, thumbnail: prepared.1, fromCamera: fromCamera))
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
