import AVFoundation
import SwiftUI

/// AVCaptureSession は専用のキューでだけ触る
final class CameraController: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera")
    var onPhoto: (@MainActor @Sendable (Data) -> Void)?

    func start() async -> Bool {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        return await withCheckedContinuation { continuation in
            queue.async {
                if self.session.inputs.isEmpty {
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .photo
                    if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                       let input = try? AVCaptureDeviceInput(device: device),
                       self.session.canAddInput(input), self.session.canAddOutput(self.output) {
                        self.session.addInput(input)
                        self.session.addOutput(self.output)
                    }
                    self.session.commitConfiguration()
                }
                if !self.session.inputs.isEmpty { self.session.startRunning() }
                continuation.resume(returning: !self.session.inputs.isEmpty)
            }
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    func capture() {
        queue.async {
            guard self.session.isRunning else { return }
            self.output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation(), let onPhoto else { return }
        Task { @MainActor in onPhoto(data) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

struct CameraView: View {
    @Environment(\.dismiss) private var dismiss
    let capture: CaptureModel
    /// 渡されたときは「このまま送る」を出す（送る前の画面を開かずに、既定値で送る）
    var send: (() -> Void)?
    @State private var camera = CameraController()
    @State private var unavailable = false
    @State private var taken = 0

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                Color.black
                if unavailable {
                    Text("カメラを使えません。設定アプリでカメラを許可してください。").foregroundStyle(.white).padding()
                } else {
                    CameraPreview(session: camera.session)
                }
            }
            PhotoStrip(capture: capture)
            if let send {
                Button { send() } label: {
                    Label("このまま送る", systemImage: "paperplane.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(capture.photos.isEmpty || capture.isBusy)
                .padding(.horizontal)
            }
            HStack {
                Button("閉じる") { dismiss() }.frame(width: 80, height: 44)
                Spacer()
                Button {
                    camera.capture()
                    taken += 1
                } label: {
                    Circle().strokeBorder(lineWidth: 4).frame(width: 72, height: 72)
                }
                .disabled(unavailable || capture.isFull)
                .accessibilityLabel("シャッター")
                Spacer()
                // 縮小が終わるまで待つ（閉じた後に写真が届いて、使われないことがないように）
                Button(send == nil ? "完了" : "次へ") { dismiss() }
                    .bold().frame(width: 80, height: 44)
                    .disabled(capture.photos.isEmpty || capture.isBusy)
            }
            .padding(.horizontal)
        }
        .padding(.bottom)
        .sensoryFeedback(.impact, trigger: taken)
        .task {
            camera.onPhoto = { data in Task { await capture.add(data, fromCamera: true) } }
            unavailable = await !camera.start()
        }
        .onDisappear { camera.stop() }
    }
}

struct PhotoStrip: View {
    let capture: CaptureModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(capture.photos) { photo in
                    Button {
                        capture.photos.removeAll { $0.id == photo.id }
                    } label: {
                        Image(uiImage: photo.thumbnail)
                            .resizable().scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(.rect(cornerRadius: 8))
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .black)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("この写真を消す")
                }
            }
            .padding(.horizontal)
        }
        .frame(height: 64)
    }
}
