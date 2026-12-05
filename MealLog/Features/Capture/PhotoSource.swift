import PhotosUI
import SwiftUI

/// 写真を1枚だけ用意する（撮るか、写真アプリから）。記録済みの食事や履歴の画像の差し替えに使う。
struct OnePhotoMenu<Label: View>: View {
    let done: (Data) -> Void
    var extra: [(title: String, role: ButtonRole?, action: () -> Void)] = []
    @ViewBuilder let label: Label

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var picked: PhotosPickerItem?
    @State private var capture = CaptureModel()

    var body: some View {
        Menu {
            Button("撮る", systemImage: "camera") {
                capture = CaptureModel()
                showCamera = true
            }
            Button("写真から選ぶ", systemImage: "photo") { showLibrary = true }
            ForEach(extra.indices, id: \.self) { index in
                Button(extra[index].title, role: extra[index].role, action: extra[index].action)
            }
        } label: {
            label
        }
        .photosPicker(isPresented: $showLibrary, selection: $picked, matching: .images, preferredItemEncoding: .current)
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            // 何枚撮っても、最後の1枚を使う
            if let jpeg = capture.photos.last?.output.jpeg { done(jpeg) }
        }) { CameraView(capture: capture) }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let output = await Task.detached(priority: .userInitiated, operation: { PhotoProcessor.process(data) }).value {
                    done(output.jpeg)
                }
                picked = nil
            }
        }
    }
}
