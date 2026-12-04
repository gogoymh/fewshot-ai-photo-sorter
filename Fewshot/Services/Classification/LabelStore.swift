import Foundation
import Observation
import OSLog
import Photos
import SwiftData

/// 라벨 변경을 한곳에서 처리한다: 레코드 갱신 → 앨범 반영 → 엔진에 알림
@Observable
final class LabelStore {
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let albumSync: AlbumSync
    @ObservationIgnored private let engine: ClassificationEngine
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.bundleID, category: "LabelStore")

    init(context: ModelContext, albumSync: AlbumSync, engine: ClassificationEngine) {
        self.context = context
        self.albumSync = albumSync
        self.engine = engine
    }

    // MARK: - 조회

    func classes() -> [PhotoClass] {
        (try? context.fetch(FetchDescriptor<PhotoClass>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
    }

    func photoClass(id: UUID?) -> PhotoClass? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<PhotoClass>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func record(for assetID: String) -> AssetRecord? {
        var descriptor = FetchDescriptor<AssetRecord>(predicate: #Predicate { $0.assetID == assetID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func records(for assetIDs: [String]) -> [String: AssetRecord] {
        guard !assetIDs.isEmpty else { return [:] }
        let descriptor = FetchDescriptor<AssetRecord>(predicate: #Predicate { assetIDs.contains($0.assetID) })
        let records = (try? context.fetch(descriptor)) ?? []
        return Dictionary(records.map { ($0.assetID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 자동 탭에서 확인할 사진: 수동 탭으로 되돌린 사진의 AI 예측(신뢰도 높은 순), 그다음 AI가 확정했고 아직 확인하지 않은 사진(최근 순).
    /// AI가 확정한 사진은 이미 클래스와 갤러리에 들어가 있고, 여기서 맞는지 확인하거나 고친다.
    /// 곧 자동 확정될 예측은 빼서 자동 분류 도중 사진이 잠깐 나타났다 사라지지 않게 한다.
    func pendingReviewRecords(limit: Int) -> [AssetRecord] {
        let auto: String? = LabelSource.auto.rawValue
        var descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate {
                $0.labelSourceRaw == auto
                    || ($0.labelClassID == nil && $0.predictedClassID != nil && !$0.isSkipped && $0.excludedFromAutoSort)
            },
            sortBy: [SortDescriptor(\.predictionConfidence, order: .reverse), SortDescriptor(\.labeledAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 갤러리 썸네일 배지: 확정 라벨과 검수 대기 예측
    func galleryBadges() -> [String: GalleryView.Badge] {
        let descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.labelClassID != nil || ($0.predictedClassID != nil && !$0.isSkipped) }
        )
        let records = (try? context.fetch(descriptor)) ?? []
        var badges: [String: GalleryView.Badge] = [:]
        for record in records {
            if let id = record.labelClassID {
                badges[record.assetID] = .init(classID: id, isPrediction: false)
            } else if !record.excludedFromAutoSort {
                // 곧 확정되거나 (무료 한도를 넘어) 지워질 예측은 배지를 달지 않는다.
                continue
            } else if let id = record.predictedClassID {
                badges[record.assetID] = .init(classID: id, isPrediction: true)
            }
        }
        return badges
    }

    /// 분류가 확정된 사진 전체 (최근에 분류한 순). 잘못 분류한 사진을 찾아 고치기 쉽게 한다.
    func labeledAssetIDs() -> [String] {
        let descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.labelClassID != nil },
            sortBy: [SortDescriptor(\.labeledAt, order: .reverse)]
        )
        return ((try? context.fetch(descriptor)) ?? []).map(\.assetID)
    }

    /// 이 클래스로 확정된 사진 (최근에 분류한 순)
    func assetIDs(labeledAs classID: UUID) -> [String] {
        let id: UUID? = classID
        let descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.labelClassID == id },
            sortBy: [SortDescriptor(\.labeledAt, order: .reverse)]
        )
        return ((try? context.fetch(descriptor)) ?? []).map(\.assetID)
    }

    func skippedAssetIDs() -> [String] {
        let descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.isSkipped && $0.labelClassID == nil },
            sortBy: [SortDescriptor(\.assetCreationDate, order: .reverse)]
        )
        return ((try? context.fetch(descriptor)) ?? []).map(\.assetID)
    }

    // MARK: - 변경

    func clearPrediction(assetID: String) {
        guard let record = record(for: assetID) else { return }
        record.predictedClassID = nil
        record.predictionConfidence = 0
        record.predictedAt = nil
        save()
        engine.updateCounts()
    }

    /// 보관함에서 지워진 사진의 라벨과 예측을 지워 자동 탭의 확인 목록에서 뺀다.
    func forgetMissingAsset(assetID: String) {
        guard let record = record(for: assetID) else { return }
        record.clearLabel()
        record.predictedClassID = nil
        record.predictionConfidence = 0
        record.predictedAt = nil
        save()
        engine.updateCounts()
    }

    /// 라벨을 붙인다. 되돌리기용 스냅샷을 돌려준다.
    @discardableResult
    func setLabel(asset: PHAsset, classID: UUID, source: LabelSource) -> AssetRecordSnapshot {
        let existing = record(for: asset.localIdentifier)
        let snapshot = AssetRecordSnapshot(assetID: asset.localIdentifier, record: existing)
        let record = existing ?? insertRecord(for: asset)
        let oldClass = photoClass(id: record.labelClassID)
        record.applyLabel(classID, source: source)
        save()

        let newClass = photoClass(id: classID)
        let assetID = asset.localIdentifier
        Task { await albumSync.move(assetID: assetID, from: oldClass, to: newClass) }
        engine.noteLabelChanged(assetID: assetID)
        return snapshot
    }

    /// 건너뛰기: 분류 덱/검수 덱/자동 분류에서 빠진다. 갤러리에서 다시 분류할 수 있다.
    @discardableResult
    func skip(asset: PHAsset) -> AssetRecordSnapshot {
        let existing = record(for: asset.localIdentifier)
        let snapshot = AssetRecordSnapshot(assetID: asset.localIdentifier, record: existing)
        let record = existing ?? insertRecord(for: asset)
        record.isSkipped = true
        record.predictedClassID = nil
        record.predictionConfidence = 0
        record.predictedAt = nil
        save()
        engine.updateCounts()
        return snapshot
    }

    /// 라벨과 건너뜀 표시를 지워 다시 분류 대상으로 만든다.
    func clearLabel(assetID: String) {
        guard let record = record(for: assetID) else { return }
        let oldClass = photoClass(id: record.labelClassID)
        record.clearLabel()
        record.isSkipped = false
        record.excludedFromAutoSort = true
        save()
        Task { await albumSync.move(assetID: assetID, from: oldClass, to: nil) }
        engine.noteLabelsReset()
        engine.noteReturnedToSort()
    }

    // MARK: - 여러 장 한 번에 (갤러리 선택)

    /// 고른 사진을 모두 이 클래스로 분류한다. 건너뛴 사진·AI 예측·다른 클래스 사진 모두 덮어쓴다.
    func setLabel(assets: [PHAsset], classID: UUID) {
        guard !assets.isEmpty else { return }
        let existing = records(for: assets.map(\.localIdentifier))
        var moves: [(assetID: String, from: PhotoClass?)] = []
        for asset in assets {
            let record = existing[asset.localIdentifier] ?? insertRecord(for: asset)
            moves.append((asset.localIdentifier, photoClass(id: record.labelClassID)))
            record.applyLabel(classID, source: .manual)
        }
        save()
        let newClass = photoClass(id: classID)
        Task { await albumSync.moveAll(moves, to: newClass) }
        engine.noteLabelsChanged(assetIDs: assets.map(\.localIdentifier))
    }

    /// 고른 사진의 분류와 건너뜀을 모두 지워 분류 탭에 다시 나오게 한다.
    func clearLabels(assetIDs: [String]) {
        let records = records(for: assetIDs)
        guard !records.isEmpty else { return }
        var moves: [(assetID: String, from: PhotoClass?)] = []
        for (assetID, record) in records {
            moves.append((assetID, photoClass(id: record.labelClassID)))
            record.clearLabel()
            record.isSkipped = false
            record.excludedFromAutoSort = true
        }
        save()
        Task { await albumSync.moveAll(moves, to: nil) }
        engine.noteLabelsReset()
        engine.noteReturnedToSort()
    }

    // MARK: - 자동 확정

    /// AI 예측을 검토 없이 바로 클래스로 확정하고 사진 앱 앨범에도 넣는다.
    /// 출처는 `.auto`라 학습 샘플로 쓰지 않는다. 사용자가 분류 탭으로 되돌린 사진은 검토 탭에 남긴다.
    /// - Parameter limit: 이번에 확정할 수 있는 최대 장수 (무료 플랜의 오늘 남은 한도, Pro는 nil).
    ///   신뢰도 높은 예측부터 확정하고, 넘친 예측은 지워 분류 탭에 다시 나오게 한다.
    ///   임베딩은 남아 있어 다음 날 다시 예측해 확정한다.
    func autoApplyPredictions(limit: Int?) {
        let descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate {
                $0.labelClassID == nil && $0.predictedClassID != nil && !$0.isSkipped && !$0.excludedFromAutoSort
            },
            sortBy: [SortDescriptor(\.predictionConfidence, order: .reverse)]
        )
        let pending = (try? context.fetch(descriptor)) ?? []
        guard !pending.isEmpty else { return }
        let (applying, overflow) = Self.splitForAutoApply(pending, limit: limit)
        for record in overflow {
            record.predictedClassID = nil
            record.predictedAt = nil
        }
        var byClass: [UUID: [String]] = [:]
        for record in applying {
            guard let classID = record.predictedClassID else { continue }
            record.applyLabel(classID, source: .auto)
            byClass[classID, default: []].append(record.assetID)
        }
        save()
        queueAutoAlbumMoves(byClass)
        engine.noteAutoApplied()
    }

    /// 신뢰도 높은 순으로 정렬된 예측을 이번에 확정할 것과 한도를 넘친 것으로 나눈다. `limit`이 nil이면 모두 확정한다.
    static func splitForAutoApply<T>(_ sorted: [T], limit: Int?) -> (apply: [T], overflow: [T]) {
        guard let limit else { return (sorted, []) }
        let count = min(max(0, limit), sorted.count)
        return (Array(sorted.prefix(count)), Array(sorted.dropFirst(count)))
    }

    /// 자동 확정은 몇 장마다 일어나므로 사진 앱 앨범 반영은 2초 단위로 모아서 한다.
    /// (사진 앱 변경이 잦으면 보관함 변경 알림이 계속 와서 화면이 자주 다시 그려진다)
    @ObservationIgnored private var queuedAutoMoves: [UUID: [String]] = [:]
    @ObservationIgnored private var autoMoveFlush: Task<Void, Never>?

    private func queueAutoAlbumMoves(_ byClass: [UUID: [String]]) {
        for (classID, assetIDs) in byClass { queuedAutoMoves[classID, default: []] += assetIDs }
        guard autoMoveFlush == nil else { return }
        autoMoveFlush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            let moves = queuedAutoMoves
            queuedAutoMoves = [:]
            autoMoveFlush = nil
            for (classID, assetIDs) in moves {
                await albumSync.moveAll(assetIDs.map { (assetID: $0, from: PhotoClass?.none) }, to: photoClass(id: classID))
            }
        }
    }

    func restore(_ snapshot: AssetRecordSnapshot) {
        guard let record = record(for: snapshot.assetID) else { return }
        let currentClass = photoClass(id: record.labelClassID)
        // 레코드가 원래 없었더라도 임베딩 캐시는 남겨 두고 상태만 되돌린다.
        snapshot.restore(into: record)
        save()
        let restoredClass = photoClass(id: snapshot.labelClassID)
        let assetID = snapshot.assetID
        Task { await albumSync.move(assetID: assetID, from: currentClass, to: restoredClass) }
        engine.noteLabelsReset()
    }

    // MARK: - 클래스

    func addClass(name: String, emoji: String, colorIndex: Int) -> PhotoClass {
        let order = (classes().map(\.sortOrder).max() ?? -1) + 1
        let photoClass = PhotoClass(name: name, emoji: emoji, colorIndex: colorIndex, sortOrder: order)
        context.insert(photoClass)
        save()
        engine.noteLabelsReset()
        return photoClass
    }

    func updateClass(_ photoClass: PhotoClass, name: String, emoji: String, colorIndex: Int) {
        let renamed = photoClass.name != name
        photoClass.name = name
        photoClass.emoji = emoji
        photoClass.colorIndex = colorIndex
        save()
        if renamed {
            Task { await albumSync.rename(photoClass) }
        }
    }

    func reorderClasses(_ ordered: [PhotoClass]) {
        for (index, photoClass) in ordered.enumerated() {
            photoClass.sortOrder = index
        }
        save()
    }

    /// 클래스를 지우고, 그 클래스의 라벨/예측을 비운다. 사진 앱 앨범은 남긴다.
    func deleteClass(_ photoClass: PhotoClass) {
        let classID: UUID? = photoClass.id
        let affected = (try? context.fetch(FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.labelClassID == classID || $0.predictedClassID == classID }
        ))) ?? []
        for record in affected {
            if record.labelClassID == classID { record.clearLabel() }
            if record.predictedClassID == classID {
                record.predictedClassID = nil
                record.predictionConfidence = 0
                record.predictedAt = nil
            }
        }
        context.delete(photoClass)
        save()
        engine.noteLabelsReset()
    }

    func labeledCount(classID: UUID) -> Int {
        let id: UUID? = classID
        let descriptor = FetchDescriptor<AssetRecord>(predicate: #Predicate { $0.labelClassID == id })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 앨범 동기화를 켰을 때 기존 라벨을 앨범에 반영
    func syncAllAlbums() async {
        let classesByID = Dictionary(classes().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let labeled = (try? context.fetch(FetchDescriptor<AssetRecord>(predicate: #Predicate { $0.labelClassID != nil }))) ?? []
        let pairs = labeled.compactMap { record -> (assetID: String, photoClass: PhotoClass)? in
            guard let id = record.labelClassID, let photoClass = classesByID[id] else { return nil }
            return (record.assetID, photoClass)
        }
        await albumSync.syncAll(labels: pairs)
        save()
    }

    /// 모든 라벨/예측/임베딩을 지운다. (클래스는 남긴다)
    func resetAllRecords() {
        try? context.delete(model: AssetRecord.self)
        save()
        engine.noteLabelsReset()
    }

    // MARK: - 통계

    struct ReviewStats {
        let reviewed: Int
        let accepted: Int
        var accuracy: Double? { reviewed > 0 ? Double(accepted) / Double(reviewed) : nil }
    }

    /// 최근 검수 결과로 본 자동 분류 정확도
    func recentReviewStats(limit: Int = 100) -> ReviewStats {
        let accepted = LabelSource.reviewAccepted.rawValue
        let corrected = LabelSource.reviewCorrected.rawValue
        var descriptor = FetchDescriptor<AssetRecord>(
            predicate: #Predicate { $0.labelSourceRaw == accepted || $0.labelSourceRaw == corrected },
            sortBy: [SortDescriptor(\.labeledAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        let records = (try? context.fetch(descriptor)) ?? []
        return ReviewStats(reviewed: records.count, accepted: records.filter { $0.labelSourceRaw == accepted }.count)
    }

    // MARK: -

    private func insertRecord(for asset: PHAsset) -> AssetRecord {
        let record = AssetRecord(
            assetID: asset.localIdentifier,
            isVideo: asset.mediaType == .video,
            assetCreationDate: asset.creationDate
        )
        context.insert(record)
        return record
    }

    private func save() {
        do {
            try context.save()
        } catch {
            logger.error("저장 실패: \(error.localizedDescription)")
        }
    }
}
