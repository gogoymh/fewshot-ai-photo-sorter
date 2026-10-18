import Foundation
import Observation
import OSLog
import Photos
import SwiftData

/// 자동 분류 파이프라인.
///
/// 1. 라벨링된 샘플의 임베딩을 계산해 분류기를 만든다.
/// 2. 아직 손대지 않은 사진/동영상의 임베딩을 계산해 클래스를 예측한다.
/// 3. 신뢰도가 기준 이상이면 검수 대기열에 올리고, 아니면 분류 덱에 남긴다.
/// 4. 라벨이 쌓일 때마다 분류기를 다시 만들어 예측을 갱신한다. (샘플이 늘수록 정확해진다)
@Observable
final class ClassificationEngine {
    enum Phase: Equatable {
        case idle
        case preparing
        case learning(done: Int, total: Int)
        case classifying(done: Int, total: Int)
    }

    enum StopReason: Equatable {
        case finished
        /// 무료 플랜: 검토 대기가 한도만큼 찼다. 검토해서 줄어들면 다시 채운다.
        case pendingLimitReached
        case cancelled
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastStopReason: StopReason?
    /// 검수 대기 장수
    private(set) var pendingReviewCount = 0
    /// 예측이 갱신될 때마다 올라간다. 검수 덱이 이 값을 보고 다시 채운다.
    private(set) var predictionsVersion = 0
    /// 라벨이 바뀔 때마다 올라간다. 활성화 상태 표시용.
    private(set) var labelsVersion = 0
    /// 갤러리에서 분류·건너뜀을 취소해 분류 탭으로 되돌린 사진이 생길 때마다 올라간다.
    private(set) var returnedToSortVersion = 0

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let modelStore: EmbeddingModelStore
    @ObservationIgnored private let runtime: EmbeddingRuntime
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let purchases: PurchaseManager
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.bundleID, category: "Engine")

    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var sampleTask: Task<Void, Never>?
    @ObservationIgnored private var labelsSinceRefresh = 0
    @ObservationIgnored private var pendingSampleIDs: [String] = []

    init(
        context: ModelContext, library: PhotoLibrary, modelStore: EmbeddingModelStore,
        runtime: EmbeddingRuntime, settings: AppSettings, purchases: PurchaseManager
    ) {
        self.context = context
        self.library = library
        self.modelStore = modelStore
        self.runtime = runtime
        self.settings = settings
        self.purchases = purchases
        updatePendingCount()
    }

    var isRunning: Bool { runTask != nil }

    // MARK: - 상태

    func activationStatus() -> ActivationStatus {
        let classes = (try? context.fetch(FetchDescriptor<PhotoClass>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let counts = labeledCounts()
        return ActivationStatus(
            required: settings.minSamplesPerClass,
            progress: classes.map { .init(classID: $0.id, count: counts[$0.id] ?? 0) }
        )
    }

    /// 클래스별 학습 샘플 수 (AI 자동 확정은 빼고 센다)
    func labeledCounts() -> [UUID: Int] {
        let descriptor = FetchDescriptor<AssetRecord>(predicate: #Predicate { $0.labelClassID != nil })
        let labeled = ((try? context.fetch(descriptor)) ?? []).filter(\.isTrainingLabel)
        var counts: [UUID: Int] = [:]
        for record in labeled {
            if let id = record.labelClassID { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// Pro는 AI 예측을 검토 없이 확정한다. 검토 대기는 사용자가 분류 탭으로 되돌린 사진만 남는다.
    var autoAppliesPredictions: Bool { purchases.isPro }

    func updatePendingCount() {
        let descriptor = autoAppliesPredictions
            ? FetchDescriptor<AssetRecord>(predicate: #Predicate {
                $0.labelClassID == nil && $0.predictedClassID != nil && !$0.isSkipped && $0.excludedFromAutoSort
            })
            : FetchDescriptor<AssetRecord>(predicate: #Predicate {
                $0.labelClassID == nil && $0.predictedClassID != nil && !$0.isSkipped
            })
        pendingReviewCount = (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 지금 자동 분류를 돌릴 수 있는 조건인지
    var canRun: Bool {
        modelStore.isReady && library.canRead && activationStatus().isReady
    }

    // MARK: - 실행

    /// 자동 분류를 시작한다.
    /// 무료 사용자는 검토 대기가 `AppConfig.Free.maxPendingReview`장이 될 때까지만 분류하고 멈춘다.
    func start() {
        guard runTask == nil, canRun else { return }
        let room = purchases.isPro ? Int.max : AppConfig.Free.maxPendingReview - pendingReviewCount
        guard room > 0 else {
            lastStopReason = .pendingLimitReached
            return
        }
        runTask = Task { [weak self] in
            guard let self else { return }
            let reason = await self.run(pendingRoom: room)
            self.finish(reason)
        }
    }

    func stop() {
        runTask?.cancel()
    }

    /// 백그라운드 작업(BGProcessingTask)용. 끝날 때까지 기다린다.
    func runToCompletion() async {
        guard runTask == nil, canRun, purchases.isPro else { return }
        let task = Task { [weak self] in
            guard let self else { return }
            let reason = await self.run(pendingRoom: .max)
            self.finish(reason)
        }
        runTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ reason: StopReason) {
        runTask = nil
        phase = .idle
        lastStopReason = reason
        updatePendingCount()
        if restartWhenFinished {
            restartWhenFinished = false
            start()
        }
    }

    /// - Parameter pendingRoom: 이번에 새로 검토 대기에 올릴 수 있는 장수 (Pro는 무제한)
    private func run(pendingRoom: Int) async -> StopReason {
        phase = .preparing

        // 1. 학습 샘플 임베딩
        let labeled = fetchRecords(#Predicate { $0.labelClassID != nil }).filter(\.isTrainingLabel)
        let missing = labeled.filter { $0.embeddingVector == nil && !$0.embeddingFailed }
        for (index, record) in missing.enumerated() {
            if Task.isCancelled { return .cancelled }
            phase = .learning(done: index, total: missing.count)
            do {
                try await embed(record)
            } catch EmbeddingRuntime.RuntimeError.modelMissing {
                return .failed(String(localized: "The AI model file is missing."))
            } catch {
                logger.error("샘플 임베딩 실패: \(error.localizedDescription)")
            }
        }
        save()

        // 2. 분류기 만들고 캐시된 임베딩의 예측부터 갱신
        guard let classifier = buildClassifier() else { return .finished }
        refreshPredictions(using: classifier)

        // 3. 새 사진 임베딩 + 예측
        let records = fetchRecords(nil)
        var byID: [String: AssetRecord] = [:]
        for record in records { byID[record.assetID] = record }

        let assets = library.assets
        var candidates: [PHAsset] = []
        assets.enumerateObjects { asset, _, stop in
            if let record = byID[asset.localIdentifier],
               record.isLabeled || record.isSkipped || record.embeddingFailed || record.embeddingVector != nil {
                return
            }
            candidates.append(asset)
        }

        var processed = 0
        /// 이번 실행에서 새로 검토 대기에 올린 장수
        var added = 0
        var reason: StopReason = .finished
        let threshold = settings.strictness.threshold
        let isLimited = pendingRoom != .max
        for asset in candidates {
            if Task.isCancelled {
                reason = .cancelled
                break
            }
            if isLimited, added >= pendingRoom {
                reason = .pendingLimitReached
                break
            }
            // 무료는 검토 대기 한도까지 얼마나 찼는지, Pro는 전체 중 몇 장을 처리했는지 보여 준다.
            phase = isLimited
                ? .classifying(done: added, total: pendingRoom)
                : .classifying(done: processed, total: candidates.count)

            let record = byID[asset.localIdentifier] ?? insertRecord(for: asset)
            // 사용자가 그 사이 직접 분류했을 수 있다.
            if record.isLabeled || record.isSkipped { continue }

            let inputs = await library.embeddingInputs(for: asset)
            do {
                guard !inputs.isEmpty else { throw EmbeddingRuntime.RuntimeError.emptyInput }
                let vector = try await runtime.embed(images: inputs)
                record.embeddingVector = vector
                if !record.isLabeled, !record.isSkipped,
                   let prediction = classifier.predict(vector), prediction.confidence >= threshold {
                    record.predictedClassID = prediction.classID
                    record.predictionConfidence = prediction.confidence
                    record.predictedAt = .now
                    added += 1
                }
            } catch {
                record.embeddingFailed = true
                logger.error("임베딩 실패 \(asset.localIdentifier): \(error.localizedDescription)")
            }

            processed += 1
            if processed % 5 == 0 {
                // Pro는 화면에 '검토 대기'로 알리기 전에 확정해, 검토 탭에 잠깐 나타났다 사라지지 않게 한다.
                autoApplyIfPro()
                save()
                updatePendingCount()
                predictionsVersion += 1
            }
        }

        autoApplyIfPro()
        save()
        predictionsVersion += 1
        return reason
    }

    // MARK: - Pro 자동 확정

    /// Pro: 검토 대기 예측을 검토 없이 클래스로 확정한다. (AppEnvironment가 LabelStore와 연결)
    @ObservationIgnored var autoApply: (() -> Void)?
    @ObservationIgnored private var restartWhenFinished = false

    private func autoApplyIfPro() {
        guard purchases.isPro else { return }
        autoApply?()
    }

    /// 자동 확정 뒤 화면을 갱신한다. 사람이 확인한 라벨이 아니라 분류기 갱신은 하지 않는다.
    func noteAutoApplied() {
        labelsVersion += 1
        updatePendingCount()
        predictionsVersion += 1
    }

    /// Pro가 되었을 때: 무료 한도로 돌던 분류를 멈추고 남은 사진 전체로 다시 시작한다.
    func restartForPro() {
        guard purchases.isPro else { return }
        autoApplyIfPro()
        if runTask != nil {
            restartWhenFinished = true
            runTask?.cancel()
        } else {
            start()
        }
    }

    // MARK: - 라벨 변경 알림

    /// 사용자가 라벨을 붙이거나 고쳤을 때 부른다. 새 샘플의 임베딩을 계산하고 주기적으로 예측을 갱신한다.
    func noteLabelChanged(assetID: String) {
        noteLabelsChanged(assetIDs: [assetID])
    }

    /// 여러 장의 라벨이 한 번에 바뀌었을 때 (갤러리 여러 장 선택)
    func noteLabelsChanged(assetIDs: [String]) {
        guard !assetIDs.isEmpty else { return }
        labelsVersion += 1
        labelsSinceRefresh += assetIDs.count
        updatePendingCount()
        refillPendingIfNeeded()

        guard modelStore.isReady else { return }
        pendingSampleIDs.append(contentsOf: assetIDs)
        processSampleQueue()
    }

    func noteReturnedToSort() {
        returnedToSortVersion += 1
    }

    /// 무료 플랜: 검토 대기가 한도에서 몇 장 빠지면 다시 채운다. (한 장마다 돌리면 매번 준비 비용이 들어 묶어서 채운다)
    private func refillPendingIfNeeded() {
        guard !purchases.isPro, lastStopReason == .pendingLimitReached,
              pendingReviewCount <= AppConfig.Free.maxPendingReview - AppConfig.Free.pendingRefillBatch else { return }
        start()
    }

    func noteLabelsReset() {
        labelsVersion += 1
        labelsSinceRefresh = 0
        updatePendingCount()
        predictionsVersion += 1
    }

    private func processSampleQueue() {
        guard sampleTask == nil else { return }
        sampleTask = Task { [weak self] in
            guard let self else { return }
            while !self.pendingSampleIDs.isEmpty {
                let id = self.pendingSampleIDs.removeFirst()
                guard let record = self.record(for: id), record.isLabeled, record.embeddingVector == nil else { continue }
                try? await self.embed(record)
            }
            self.save()
            self.sampleTask = nil

            let activation = self.activationStatus()
            if activation.isReady, self.labelsSinceRefresh >= AppConfig.Classification.refreshEveryNewLabels,
               let classifier = self.buildClassifier() {
                self.labelsSinceRefresh = 0
                self.refreshPredictions(using: classifier)
            }
            // 샘플이 다 모였으면 자동 분류를 이어서 돌린다.
            if activation.isReady, !self.isRunning {
                self.start()
            }
        }
    }

    // MARK: - 내부

    private func embed(_ record: AssetRecord) async throws {
        guard let asset = library.asset(id: record.assetID) else {
            record.embeddingFailed = true
            return
        }
        let inputs = await library.embeddingInputs(for: asset)
        guard !inputs.isEmpty else {
            record.embeddingFailed = true
            return
        }
        record.embeddingVector = try await runtime.embed(images: inputs)
    }

    /// 클래스당 최근 샘플 최대 300개로 분류기를 만든다. AI가 자동 확정한 사진은 쓰지 않는다 (틀린 분류가 스스로 강화되지 않게).
    private func buildClassifier() -> Classifier? {
        let labeled = fetchRecords(#Predicate { $0.labelClassID != nil })
            .filter(\.isTrainingLabel)
            .sorted { ($0.labeledAt ?? .distantPast) > ($1.labeledAt ?? .distantPast) }
        var perClass: [UUID: Int] = [:]
        var samples: [Classifier.Sample] = []
        for record in labeled {
            guard let classID = record.labelClassID, let vector = record.embeddingVector else { continue }
            guard perClass[classID, default: 0] < 300 else { continue }
            perClass[classID, default: 0] += 1
            samples.append(.init(classID: classID, vector: vector))
        }
        let classifier = Classifier(samples: samples)
        return classifier.canPredict ? classifier : nil
    }

    /// 임베딩이 있는 미분류 에셋의 예측을 다시 계산한다.
    private func refreshPredictions(using classifier: Classifier) {
        let candidates = fetchRecords(#Predicate { $0.labelClassID == nil && !$0.isSkipped && $0.embedding != nil })
            .filter { $0.embeddingVector != nil }
        guard !candidates.isEmpty else { return }

        let threshold = settings.strictness.threshold
        let predictions = classifier.predict(batch: candidates.map { $0.embeddingVector ?? [] })
        for (record, prediction) in zip(candidates, predictions) {
            if let prediction, prediction.confidence >= threshold {
                if record.predictedClassID != prediction.classID {
                    record.predictedAt = .now
                }
                record.predictedClassID = prediction.classID
                record.predictionConfidence = prediction.confidence
            } else {
                record.predictedClassID = nil
                record.predictionConfidence = prediction?.confidence ?? 0
                record.predictedAt = nil
            }
        }
        autoApplyIfPro()
        save()
        updatePendingCount()
        predictionsVersion += 1
    }

    /// 설정(엄격도)이 바뀌었을 때 예측을 다시 계산한다.
    func recomputePredictions() {
        guard let classifier = buildClassifier() else { return }
        refreshPredictions(using: classifier)
    }

    private func insertRecord(for asset: PHAsset) -> AssetRecord {
        let record = AssetRecord(
            assetID: asset.localIdentifier,
            isVideo: asset.mediaType == .video,
            assetCreationDate: asset.creationDate
        )
        context.insert(record)
        return record
    }

    private func record(for assetID: String) -> AssetRecord? {
        var descriptor = FetchDescriptor<AssetRecord>(predicate: #Predicate { $0.assetID == assetID })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func fetchRecords(_ predicate: Predicate<AssetRecord>?) -> [AssetRecord] {
        (try? context.fetch(FetchDescriptor<AssetRecord>(predicate: predicate))) ?? []
    }

    private func save() {
        do {
            try context.save()
        } catch {
            logger.error("저장 실패: \(error.localizedDescription)")
        }
    }
}
