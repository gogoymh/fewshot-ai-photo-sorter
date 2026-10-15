import Photos
import PhotosUI
import UIKit

/// '선택한 사진만 허용' 상태에서 접근할 사진을 다시 고르게 한다.
enum PHPhotoLibraryLimitedPicker {
    static func present(from controller: UIViewController) {
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
    }
}
