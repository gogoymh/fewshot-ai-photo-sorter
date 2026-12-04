import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// 카메라 탭에서 찍은 사진 또는 동영상
enum CameraCapture {
    /// 카메라가 준 원본 이미지와 촬영 정보(EXIF 등)
    case photo(UIImage, metadata: [String: Any]?)
    /// 카메라가 임시 폴더에 녹화한 파일
    case video(URL)
}

enum CaptureSaveError: LocalizedError {
    case encodingFailed
    case assetNotFound

    var errorDescription: String? {
        String(localized: "Couldn't save to your photo library.")
    }
}

extension PhotoLibrary {
    /// 찍은 사진/동영상을 보관함에 저장하고 새 에셋을 돌려준다.
    /// 사진은 기본 카메라처럼 HEIC(안 되면 JPEG)로, 촬영 정보를 그대로 담아 저장한다.
    func save(_ capture: CameraCapture) async throws -> PHAsset {
        let createdID = CreatedAssetID()
        switch capture {
        case .photo(let image, let metadata):
            // 12MP 이미지 인코딩은 무거우므로 메인 스레드 밖에서 한다. (그동안 카메라가 다시 열린다)
            let box = UncheckedBox(metadata)
            let encoded = await Task.detached(priority: .userInitiated) {
                Self.encodedPhoto(image, metadata: box.value)
            }.value
            guard let data = encoded else { throw CaptureSaveError.encodingFailed }
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
                createdID.value = request.placeholderForCreatedAsset?.localIdentifier
            }
        case .video(let url):
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                request.addResource(with: .video, fileURL: url, options: options)
                createdID.value = request.placeholderForCreatedAsset?.localIdentifier
            }
        }
        guard let id = createdID.value, let asset = asset(id: id) else { throw CaptureSaveError.assetNotFound }
        return asset
    }

    private nonisolated static func encodedPhoto(_ image: UIImage, metadata: [String: Any]?) -> Data? {
        guard let cgImage = image.cgImage else { return image.jpegData(compressionQuality: 0.92) }
        for type in [UTType.heic, UTType.jpeg] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { continue }
            var properties = metadata ?? [:]
            // 카메라 이미지는 회전하지 않은 픽셀 + 방향 값으로 온다. 방향 값을 그대로 기록해야 똑바로 보인다.
            properties[kCGImagePropertyOrientation as String] = CGImagePropertyOrientation(image.imageOrientation).rawValue
            properties[kCGImageDestinationLossyCompressionQuality as String] = 0.9
            CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
            if CGImageDestinationFinalize(destination) { return data as Data }
        }
        return nil
    }
}

/// 촬영 정보 딕셔너리를 백그라운드 인코딩 작업으로 넘기기 위한 상자 (읽기만 한다)
private nonisolated final class UncheckedBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

/// performChanges 블록 안에서 만든 에셋의 ID를 밖으로 꺼내기 위한 상자
private nonisolated final class CreatedAssetID: @unchecked Sendable {
    var value: String?
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
