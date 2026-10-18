import Photos

/// 고른 사진을 iOS 공유 시트로 넘길 수 있게 원본 파일로 꺼낸다.
///
/// 편집한 사진은 편집본을, 동영상은 동영상 파일을 꺼낸다. iCloud에만 있는 원본은 받아 온다.
/// 파일은 임시 폴더 한 곳에 모으고, 공유가 끝나면 `cleanUp()`으로 지운다.
@MainActor
enum PhotoExporter {
    nonisolated static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)

    /// - Parameter progress: 파일 하나를 꺼낼 때마다 지금까지 꺼낸 개수로 불린다.
    /// - Returns: 꺼낸 파일 URL. 취소하면 `CancellationError`를 던진다.
    static func export(_ assets: [PHAsset], progress: (Int) -> Void) async throws -> [URL] {
        cleanUp()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true

        var urls: [URL] = []
        var usedNames: Set<String> = []
        for asset in assets {
            try Task.checkCancellation()
            guard let resource = shareableResource(for: asset) else { continue }
            let url = folder.appendingPathComponent(uniqueName(fileName(for: asset, resource: resource), used: &usedNames))
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options)
            urls.append(url)
            progress(urls.count)
        }
        return urls
    }

    nonisolated static func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// 편집본이 있으면 편집본, 없으면 원본
    private static func shareableResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferred: [PHAssetResourceType] = asset.mediaType == .video ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        for type in preferred {
            if let resource = resources.first(where: { $0.type == type }) { return resource }
        }
        return resources.first
    }

    /// 편집본의 파일 이름은 "FullSizeRender.jpg"라서, 이름은 원본(IMG_1234)에서, 확장자는 꺼낸 파일에서 가져온다.
    private static func fileName(for asset: PHAsset, resource: PHAssetResource) -> String {
        let original = PHAssetResource.assetResources(for: asset)
            .first { $0.type == .photo || $0.type == .video }?.originalFilename ?? resource.originalFilename
        let base = (original as NSString).deletingPathExtension
        let ext = (resource.originalFilename as NSString).pathExtension
        return ext.isEmpty ? base : "\(base).\(ext)"
    }

    private static func uniqueName(_ name: String, used: inout Set<String>) -> String {
        var candidate = name
        var index = 2
        while used.contains(candidate.lowercased()) {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            index += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }
}
