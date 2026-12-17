#if os(iOS)
import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers

enum CameraResult: Sendable {
    case photo(Data)
    case video(URL)
}

/// Opens the camera for photos or video. The result is saved inside Lumina, not to the Photos app.
struct CameraButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var showCamera = false
    @State private var denied = false
    @State private var unavailable = false

    var body: some View {
        Button("Camera", systemImage: "camera") { Task { await open() } }
            .accessibilityIdentifier("cameraButton")
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { result in
                    showCamera = false
                    switch result {
                    case .photo(let jpeg): Task { await model.saveCapture(jpeg: jpeg) }
                    case .video(let url): Task { await model.saveCapture(videoAt: url) }
                    case nil: break
                    }
                }
                .ignoresSafeArea()
            }
            .alert("Camera access is off", isPresented: $denied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow camera access for Lumina in Settings to take photos and videos.") }
            .alert("No camera available", isPresented: $unavailable) {
                Button("OK", role: .cancel) {}
            } message: { Text("This device doesn't have a camera Lumina can use. The simulator has none, so try this on your iPhone.") }
    }

    private func open() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { unavailable = true; return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { denied = true; return }
        default: denied = true; return
        }
        // Asked up front for video sound. If declined, photos and silent video still work.
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        showCamera = true
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (CameraResult?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoQuality = .typeHigh
        picker.videoMaximumDuration = 60 * 60
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (CameraResult?) -> Void
        init(onFinish: @escaping (CameraResult?) -> Void) { self.onFinish = onFinish }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                // Claim the file before the picker goes away and cleans up its temporary copy.
                let kept = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).\(url.pathExtension.lowercased())")
                do { try FileManager.default.moveItem(at: url, to: kept); onFinish(.video(kept)) } catch { onFinish(.video(url)) }
            } else {
                onFinish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92).map(CameraResult.photo))
            }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
#endif
