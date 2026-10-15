import AVFoundation
import Observation
import Photos
import UIKit

/// 사진 보관함 접근: 권한, 에셋 목록, 썸네일, 임베딩용 이미지/프레임
@Observable
final class PhotoLibrary {
    private(set) var authorization: PHAuthorizationStatus
    /// 최신순 사진+동영상
    private(set) var assets: PHFetchResult<PHAsset> = PHFetchResult()
    /// 보관함이 바뀔 때마다 올라간다. 뷰에서 `.task(id:)` 키로 쓴다.
    private(set) var changeToken = 0

    @ObservationIgnored let imageManager = PHCachingImageManager()
    @ObservationIgnored private var observer: ChangeObserver?

    init() {
        authorization = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if canRead { start() }
    }

    var canRead: Bool { authorization == .authorized || authorization == .limited }
    var isLimited: Bool { authorization == .limited }

    func requestAccess() async {
        authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if canRead { start() }
    }

    private func start() {
        if observer == nil {
            let observer = ChangeObserver { [weak self] change in
                guard let self, let details = change.changeDetails(for: self.assets) else { return }
                // iCloud 동기화나 사진 분석으로 에셋 정보만 바뀌는 알림이 수시로 온다.
                // 그때마다 목록을 다시 불러오면 갤러리 전체가 다시 그려지므로, 목록 구성이 바뀔 때만 불러온다.
                let listChanged = !details.hasIncrementalChanges
                    || details.insertedIndexes?.isEmpty == false
                    || details.removedIndexes?.isEmpty == false
                    || details.hasMoves
                guard listChanged else { return }
                self.reload()
            }
            PHPhotoLibrary.shared().register(observer)
            self.observer = observer
        }
        reload()
    }

    func reload() {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d",
            PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue
        )
        assets = PHAsset.fetchAssets(with: options)
        changeToken += 1
    }

    /// 이 날짜 또는 그 이전에 찍은 첫 사진의 위치 (`assets`는 최신순). 없으면 `assets.count`.
    func index(ofFirstAssetOnOrBefore date: Date) -> Int {
        // 최신순 정렬이므로 이분 탐색으로 경계를 찾는다. 날짜 없는 사진은 가장 오래된 것으로 본다.
        var low = 0
        var high = assets.count
        while low < high {
            let mid = (low + high) / 2
            if (assets.object(at: mid).creationDate ?? .distantPast) > date {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// 보관함에서 가장 오래된/최신 사진의 날짜
    var dateRange: ClosedRange<Date>? {
        guard let newest = assets.firstObject?.creationDate,
              let oldest = assets.lastObject?.creationDate, oldest <= newest else { return nil }
        return oldest...newest
    }

    func asset(id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    func assets(ids: [String]) -> [String: PHAsset] {
        var map: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
            map[asset.localIdentifier] = asset
        }
        return map
    }

    // MARK: - 화면 표시용 이미지

    /// 저화질 → 고화질 순서로 이미지를 흘려보낸다.
    func images(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode = .aspectFill) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.isNetworkAccessAllowed = true
            options.resizeMode = .fast
            let requestID = imageManager.requestImage(
                for: asset, targetSize: targetSize, contentMode: contentMode, options: options
            ) { @Sendable image, info in
                if let image { continuation.yield(image) }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                if !degraded || cancelled || info?[PHImageErrorKey] != nil {
                    continuation.finish()
                }
            }
            continuation.onTermination = { @Sendable [imageManager] _ in
                imageManager.cancelImageRequest(requestID)
            }
        }
    }

    func playerItem(for asset: PHAsset) async -> AVPlayerItem? {
        await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .automatic
            imageManager.requestPlayerItem(forVideo: asset, options: options) { @Sendable item, _ in
                continuation.resume(returning: item)
            }
        }
    }

    // MARK: - 임베딩 입력

    /// 임베딩 모델에 넣을 JPEG 이미지들. 사진은 1장, 동영상은 최대 N개 프레임.
    func embeddingInputs(for asset: PHAsset) async -> [Data] {
        switch asset.mediaType {
        case .image:
            guard let image = await highQualityImage(for: asset, maxSide: AppConfig.Model.inputImageMaxSide),
                  let data = image.jpegData(compressionQuality: 0.85) else { return [] }
            return [data]
        case .video:
            return await videoFrames(for: asset, maxFrames: AppConfig.Model.maxVideoFrames)
        default:
            return []
        }
    }

    private func highQualityImage(for asset: PHAsset, maxSide: CGFloat) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = true
            options.resizeMode = .exact
            options.isSynchronous = false
            let size = CGSize(width: maxSide, height: maxSide)
            imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { @Sendable image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    private func videoFrames(for asset: PHAsset, maxFrames: Int) async -> [Data] {
        let avAsset: AVAsset? = await withCheckedContinuation { continuation in
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .fastFormat
            imageManager.requestAVAsset(forVideo: asset, options: options) { @Sendable avAsset, _, _ in
                nonisolated(unsafe) let avAsset = avAsset
                continuation.resume(returning: avAsset)
            }
        }
        guard let avAsset else { return [] }
        return await Self.extractFrames(from: avAsset, duration: asset.duration, maxFrames: maxFrames)
    }

    nonisolated private static func extractFrames(from avAsset: AVAsset, duration: TimeInterval, maxFrames: Int) async -> [Data] {
        let generator = AVAssetImageGenerator(asset: avAsset)
        generator.appliesPreferredTrackTransform = true
        let side = AppConfig.Model.inputImageMaxSide
        generator.maximumSize = CGSize(width: side, height: side)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let times = frameTimes(duration: duration, maxFrames: maxFrames)
        var frames: [Data] = []
        for seconds in times {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let (cgImage, _) = try? await generator.image(at: time),
                  let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.85) else { continue }
            frames.append(data)
        }
        return frames
    }

    /// 1초에 1프레임, 너무 길면 균등 간격으로 maxFrames개
    nonisolated static func frameTimes(duration: TimeInterval, maxFrames: Int) -> [TimeInterval] {
        guard duration > 0, maxFrames > 0 else { return [0] }
        let perSecond = max(1, Int(duration.rounded(.down)))
        let count = min(maxFrames, perSecond)
        let step = duration / Double(count)
        return (0..<count).map { step * (Double($0) + 0.5) }
    }
}

private final class ChangeObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: @MainActor (PHChange) -> Void

    init(onChange: @escaping @MainActor (PHChange) -> Void) {
        self.onChange = onChange
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [onChange] in onChange(changeInstance) }
    }
}
