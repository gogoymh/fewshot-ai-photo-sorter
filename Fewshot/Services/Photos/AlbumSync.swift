import Foundation
import OSLog
import Photos

/// 클래스별 앨범을 사진 앱에 만들고, 분류 결과를 앨범에 반영한다.
/// 원본 사진은 옮기거나 지우지 않고 앨범 멤버십만 바꾼다.
@MainActor
final class AlbumSync {
    private let logger = Logger(subsystem: AppConfig.bundleID, category: "AlbumSync")
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    private var isEnabled: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return settings.albumSyncEnabled && (status == .authorized || status == .limited)
    }

    /// 라벨 변경을 앨범에 반영한다. (이전 클래스 앨범에서 빼고 새 클래스 앨범에 넣기)
    func move(assetID: String, from oldClass: PhotoClass?, to newClass: PhotoClass?) async {
        guard isEnabled, oldClass?.id != newClass?.id else { return }
        do {
            var target: PHAssetCollection?
            if let newClass {
                target = try await ensureAlbum(for: newClass)
            }
            let source = oldClass.flatMap { album(for: $0) }
            guard target != nil || source != nil,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else { return }
            let finalTarget = target
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                if let source {
                    PHAssetCollectionChangeRequest(for: source)?.removeAssets([asset] as NSArray)
                }
                if let finalTarget {
                    PHAssetCollectionChangeRequest(for: finalTarget)?.addAssets([asset] as NSArray)
                }
            }
        } catch {
            logger.error("앨범 반영 실패: \(error.localizedDescription)")
        }
    }

    /// 이미 분류된 사진들을 한꺼번에 앨범에 넣는다. (동기화를 켰을 때)
    /// 여러 장을 한 번의 사진 앱 변경으로 옮긴다 (갤러리 여러 장 선택). 원래 클래스는 제각각일 수 있다.
    /// - Parameter newClass: nil이면 원래 앨범에서 빼기만 한다.
    func moveAll(_ items: [(assetID: String, from: PhotoClass?)], to newClass: PhotoClass?) async {
        let moving = items.filter { $0.from?.id != newClass?.id }
        guard isEnabled, !moving.isEmpty else { return }
        do {
            var target: PHAssetCollection?
            if let newClass {
                target = try await ensureAlbum(for: newClass)
            }
            var byID: [String: PHAsset] = [:]
            PHAsset.fetchAssets(withLocalIdentifiers: moving.map(\.assetID), options: nil).enumerateObjects { asset, _, _ in
                byID[asset.localIdentifier] = asset
            }
            // 원래 앨범별로 묶어서 뺀다.
            var removals: [(album: PHAssetCollection, assets: [PHAsset])] = []
            let grouped = Dictionary(grouping: moving.filter { $0.from != nil }, by: { $0.from!.id })
            for entries in grouped.values {
                guard let photoClass = entries.first?.from, let album = album(for: photoClass) else { continue }
                removals.append((album, entries.compactMap { byID[$0.assetID] }))
            }
            let additions = moving.compactMap { byID[$0.assetID] }
            let finalTarget = target
            guard finalTarget != nil || !removals.isEmpty else { return }
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                for removal in removals {
                    PHAssetCollectionChangeRequest(for: removal.album)?.removeAssets(removal.assets as NSArray)
                }
                if let finalTarget {
                    PHAssetCollectionChangeRequest(for: finalTarget)?.addAssets(additions as NSArray)
                }
            }
        } catch {
            logger.error("앨범 일괄 반영 실패: \(error.localizedDescription)")
        }
    }

    func syncAll(labels: [(assetID: String, photoClass: PhotoClass)]) async {
        guard isEnabled else { return }
        let grouped = Dictionary(grouping: labels, by: { $0.photoClass.id })
        for (_, items) in grouped {
            guard let photoClass = items.first?.photoClass else { continue }
            do {
                guard let album = try await ensureAlbum(for: photoClass) else { continue }
                let assets = PHAsset.fetchAssets(withLocalIdentifiers: items.map(\.assetID), options: nil)
                guard assets.count > 0 else { continue }
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
                }
            } catch {
                logger.error("앨범 일괄 반영 실패: \(error.localizedDescription)")
            }
        }
    }

    func rename(_ photoClass: PhotoClass) async {
        guard isEnabled, let album = album(for: photoClass) else { return }
        let title = photoClass.name
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCollectionChangeRequest(for: album)?.title = title
            }
        } catch {
            logger.error("앨범 이름 변경 실패: \(error.localizedDescription)")
        }
    }

    // MARK: -

    private func album(for photoClass: PhotoClass) -> PHAssetCollection? {
        guard let id = photoClass.albumIdentifier else { return nil }
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
    }

    private func ensureAlbum(for photoClass: PhotoClass) async throws -> PHAssetCollection? {
        if let existing = album(for: photoClass) { return existing }

        // 같은 이름의 앨범이 이미 있으면 재사용
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", photoClass.name)
        if let sameName = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject {
            photoClass.albumIdentifier = sameName.localIdentifier
            return sameName
        }

        let title = photoClass.name
        nonisolated(unsafe) var placeholderID: String?
        try await PHPhotoLibrary.shared().performChanges { @Sendable in
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            placeholderID = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let placeholderID else { return nil }
        photoClass.albumIdentifier = placeholderID
        return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [placeholderID], options: nil).firstObject
    }
}
