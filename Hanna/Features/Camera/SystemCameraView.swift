import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// iOS 기본 카메라 화면(UIImagePickerController). 사진·동영상 모드, 플래시, 전후면 전환을 그대로 쓴다.
struct SystemCameraView: UIViewControllerRepresentable {
    let onCapture: (CameraCapture) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = UIImagePickerController.availableMediaTypes(for: .camera) ?? [UTType.image.identifier]
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var parent: SystemCameraView

        init(parent: SystemCameraView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                // 피커가 닫히면 임시 녹화 파일이 지워질 수 있으므로 먼저 옮겨 둔다.
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(url.pathExtension.isEmpty ? "mov" : url.pathExtension)
                if (try? FileManager.default.copyItem(at: url, to: copy)) != nil {
                    parent.onCapture(.video(copy))
                }
            } else if let image = info[.originalImage] as? UIImage {
                parent.onCapture(.photo(image, metadata: info[.mediaMetadata] as? [String: Any]))
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}
