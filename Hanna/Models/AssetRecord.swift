import Foundation
import SwiftData

/// 확정된 라벨이 어떻게 붙었는지
enum LabelSource: String, Codable {
    /// 분류 덱에서 직접 고름
    case manual
    /// 검수 덱에서 AI 예측을 승인
    case reviewAccepted
    /// 검수 덱에서 AI 예측을 다른 클래스로 고침
    case reviewCorrected
    /// Pro: AI가 검토 없이 바로 확정. 사람이 확인한 라벨이 아니므로 학습 샘플로 쓰지 않는다.
    case auto
}

/// 사진 보관함의 사진/동영상 하나에 대한 앱의 기록.
/// 사용자가 손대거나 임베딩을 계산한 에셋만 레코드가 생긴다.
@Model
final class AssetRecord {
    /// PHAsset.localIdentifier
    @Attribute(.unique) var assetID: String
    var isVideo: Bool
    var assetCreationDate: Date?

    // 확정 라벨 (학습 데이터)
    var labelClassID: UUID?
    var labelSourceRaw: String?
    var labeledAt: Date?
    /// AI가 검토 없이 확정한 시각. 무료 플랜의 하루 한도를 셀 때 쓴다.
    /// 자동 탭에서 사용자가 확인해도 남기고(확인한다고 한도가 돌아오지 않게), 다른 클래스로 고치거나 되돌리면 지운다.
    var autoSortedAt: Date?

    /// 분류 덱에서 건너뜀. 자동 분류 대상에는 남는다.
    var isSkipped: Bool
    /// 사용자가 분류 탭으로 되돌린 사진. Pro 자동 확정에서 빼고 검토 탭에서 확인하게 한다.
    var excludedFromAutoSort: Bool = false

    // 자동 분류 예측 (검수 대기)
    var predictedClassID: UUID?
    var predictionConfidence: Double
    var predictedAt: Date?

    // 임베딩 캐시 (Float32 리틀엔디언)
    var embedding: Data?
    var embeddingVersion: Int
    /// 임베딩 계산에 실패한 에셋 (iCloud 원본 없음 등). 다음 실행에서 건너뛴다.
    var embeddingFailed: Bool

    init(assetID: String, isVideo: Bool, assetCreationDate: Date?) {
        self.assetID = assetID
        self.isVideo = isVideo
        self.assetCreationDate = assetCreationDate
        self.labelClassID = nil
        self.labelSourceRaw = nil
        self.labeledAt = nil
        self.isSkipped = false
        self.excludedFromAutoSort = false
        self.predictedClassID = nil
        self.predictionConfidence = 0
        self.predictedAt = nil
        self.embedding = nil
        self.embeddingVersion = 0
        self.embeddingFailed = false
    }
}

extension AssetRecord {
    var labelSource: LabelSource? {
        get { labelSourceRaw.flatMap(LabelSource.init(rawValue:)) }
        set { labelSourceRaw = newValue?.rawValue }
    }

    var isLabeled: Bool { labelClassID != nil }
    /// 학습 샘플로 쓸 라벨 (사람이 고르거나 확인한 것만)
    var isTrainingLabel: Bool { labelClassID != nil && labelSource != .auto }

    var isPendingReview: Bool { labelClassID == nil && predictedClassID != nil }

    /// 자동 탭에서 확인할 클래스: AI가 확정했고 아직 사용자가 확인하지 않은 클래스, 또는 수동 탭으로 되돌린 사진의 AI 예측
    var reviewClassID: UUID? {
        if labelSource == .auto { return labelClassID }
        return labelClassID == nil && !isSkipped ? predictedClassID : nil
    }

    /// 분류 덱에 다시 보여 줄 필요가 없는 상태
    var isHandledForLabeling: Bool { labelClassID != nil || isSkipped || predictedClassID != nil }

    var embeddingVector: [Float]? {
        get {
            guard let embedding, embeddingVersion == AppConfig.Model.embeddingVersion else { return nil }
            return VectorCoding.decode(embedding)
        }
        set {
            embedding = newValue.map(VectorCoding.encode)
            embeddingVersion = newValue == nil ? 0 : AppConfig.Model.embeddingVersion
        }
    }

    func applyLabel(_ classID: UUID, source: LabelSource) {
        labelClassID = classID
        labelSource = source
        labeledAt = .now
        switch source {
        case .auto: autoSortedAt = .now
        case .reviewAccepted: break
        case .manual, .reviewCorrected: autoSortedAt = nil
        }
        predictedClassID = nil
        // AI가 확정한 사진은 자동 탭에서 확인할 때 신뢰도를 보여 주려고 남겨 둔다.
        if source != .auto { predictionConfidence = 0 }
        predictedAt = nil
        isSkipped = false
    }

    func clearLabel() {
        labelClassID = nil
        labelSourceRaw = nil
        labeledAt = nil
        autoSortedAt = nil
    }
}

/// 상태를 되돌리기 위한 스냅샷
struct AssetRecordSnapshot {
    let assetID: String
    let existed: Bool
    let labelClassID: UUID?
    let labelSourceRaw: String?
    let labeledAt: Date?
    let autoSortedAt: Date?
    let isSkipped: Bool
    let predictedClassID: UUID?
    let predictionConfidence: Double
    let predictedAt: Date?

    init(assetID: String, record: AssetRecord?) {
        self.assetID = assetID
        self.existed = record != nil
        self.labelClassID = record?.labelClassID
        self.labelSourceRaw = record?.labelSourceRaw
        self.labeledAt = record?.labeledAt
        self.autoSortedAt = record?.autoSortedAt
        self.isSkipped = record?.isSkipped ?? false
        self.predictedClassID = record?.predictedClassID
        self.predictionConfidence = record?.predictionConfidence ?? 0
        self.predictedAt = record?.predictedAt
    }

    func restore(into record: AssetRecord) {
        record.labelClassID = labelClassID
        record.labelSourceRaw = labelSourceRaw
        record.labeledAt = labeledAt
        record.autoSortedAt = autoSortedAt
        record.isSkipped = isSkipped
        record.predictedClassID = predictedClassID
        record.predictionConfidence = predictionConfidence
        record.predictedAt = predictedAt
    }
}

nonisolated enum VectorCoding {
    static func encode(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func decode(_ data: Data) -> [Float] {
        let count = data.count / MemoryLayout<Float>.stride
        return [Float](unsafeUninitializedCapacity: count) { buffer, initialized in
            _ = data.copyBytes(to: buffer)
            initialized = count
        }
    }
}
