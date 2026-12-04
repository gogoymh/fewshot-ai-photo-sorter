import Accelerate
import Foundation

/// 라벨링된 임베딩으로 새 임베딩의 클래스를 맞히는 few-shot 분류기.
///
/// 클래스마다 가장 비슷한 k개 샘플과의 코사인 유사도 평균을 점수로 쓰고,
/// 점수를 temperature softmax로 확률처럼 바꿔 신뢰도로 쓴다.
/// 샘플 수가 많은 클래스가 유리해지지 않도록 클래스별 top-k 평균을 쓴다.
nonisolated struct Classifier: Sendable {
    struct Sample: Sendable {
        let classID: UUID
        let vector: [Float]
    }

    struct Prediction: Equatable, Sendable {
        let classID: UUID
        /// softmax 확률 (0...1)
        let confidence: Double
        /// 1등 클래스의 top-k 평균 코사인 유사도
        let similarity: Double
    }

    let classIDs: [UUID]
    let dimension: Int
    let neighborsPerClass: Int
    let temperature: Double

    /// d × m 행렬 (열 하나가 정규화된 샘플 하나)
    private let samplesT: [Float]
    private let sampleCount: Int
    /// 샘플별 클래스 인덱스
    private let rowClass: [Int]
    private let countsPerClass: [Int]

    init(samples: [Sample], neighborsPerClass: Int = 5, temperature: Double = 0.05) {
        self.neighborsPerClass = max(1, neighborsPerClass)
        self.temperature = temperature

        let dimension = samples.first?.vector.count ?? 0
        let valid = samples.filter { $0.vector.count == dimension && dimension > 0 }

        var ids: [UUID] = []
        var index: [UUID: Int] = [:]
        for sample in valid where index[sample.classID] == nil {
            index[sample.classID] = ids.count
            ids.append(sample.classID)
        }

        let m = valid.count
        var transposed = [Float](repeating: 0, count: m * dimension)
        var rowClass: [Int] = []
        rowClass.reserveCapacity(m)
        var counts = [Int](repeating: 0, count: ids.count)
        for (column, sample) in valid.enumerated() {
            let unit = Self.normalized(sample.vector)
            for d in 0..<dimension {
                transposed[d * m + column] = unit[d]
            }
            let classIndex = index[sample.classID]!
            rowClass.append(classIndex)
            counts[classIndex] += 1
        }

        self.classIDs = ids
        self.dimension = dimension
        self.samplesT = transposed
        self.sampleCount = m
        self.rowClass = rowClass
        self.countsPerClass = counts
    }

    /// 분류하려면 클래스가 최소 2개 있어야 한다.
    var canPredict: Bool { classIDs.count >= 2 }

    func predict(_ vector: [Float]) -> Prediction? {
        predict(batch: [vector]).first ?? nil
    }

    func predict(batch vectors: [[Float]]) -> [Prediction?] {
        guard canPredict else { return vectors.map { _ in nil } }
        let usable = vectors.map { $0.count == dimension }
        let queries = vectors.filter { $0.count == dimension }
        guard !queries.isEmpty else { return vectors.map { _ in nil } }

        let n = queries.count
        let d = dimension
        let m = sampleCount
        var queryMatrix = [Float](repeating: 0, count: n * d)
        for (row, query) in queries.enumerated() {
            let unit = Self.normalized(query)
            queryMatrix.replaceSubrange(row * d..<(row + 1) * d, with: unit)
        }

        // (n × d) · (d × m) = (n × m) 코사인 유사도
        var sims = [Float](repeating: 0, count: n * m)
        vDSP_mmul(queryMatrix, 1, samplesT, 1, &sims, 1, vDSP_Length(n), vDSP_Length(m), vDSP_Length(d))

        var results: [Prediction?] = []
        results.reserveCapacity(n)
        for row in 0..<n {
            let rowSims = sims[row * m..<(row + 1) * m]
            results.append(score(Array(rowSims)))
        }

        var iterator = results.makeIterator()
        return usable.map { $0 ? (iterator.next() ?? nil) : nil }
    }

    private func score(_ sims: [Float]) -> Prediction? {
        var perClass = [[Float]](repeating: [], count: classIDs.count)
        for (i, sim) in sims.enumerated() {
            perClass[rowClass[i]].append(sim)
        }

        let scores: [Double] = perClass.map { values in
            guard !values.isEmpty else { return -1 }
            let k = min(neighborsPerClass, values.count)
            let top = values.sorted(by: >).prefix(k)
            return Double(top.reduce(0, +)) / Double(k)
        }

        guard let maxScore = scores.max(), let best = scores.firstIndex(of: maxScore) else { return nil }
        let exps = scores.map { exp(($0 - maxScore) / temperature) }
        let total = exps.reduce(0, +)
        guard total > 0 else { return nil }
        return Prediction(classID: classIDs[best], confidence: exps[best] / total, similarity: maxScore)
    }

    static func normalized(_ vector: [Float]) -> [Float] {
        var norm: Float = 0
        vDSP_svesq(vector, 1, &norm, vDSP_Length(vector.count))
        norm = sqrt(norm)
        guard norm > 0 else { return vector }
        var divisor = norm
        var result = [Float](repeating: 0, count: vector.count)
        vDSP_vsdiv(vector, 1, &divisor, &result, 1, vDSP_Length(vector.count))
        return result
    }
}

/// 자동 분류를 시작할 수 있는지(각 클래스에 샘플이 충분한지)
nonisolated struct ActivationStatus: Equatable, Sendable {
    struct ClassProgress: Equatable, Sendable, Identifiable {
        let classID: UUID
        let count: Int
        var id: UUID { classID }
    }

    let required: Int
    let progress: [ClassProgress]

    var isReady: Bool {
        progress.count >= 2 && progress.allSatisfy { $0.count >= required }
    }

    /// 전체 진행률 (0...1). 클래스별로 required까지만 센다.
    var fraction: Double {
        guard !progress.isEmpty, required > 0 else { return 0 }
        let filled = progress.reduce(0) { $0 + min($1.count, required) }
        return Double(filled) / Double(required * progress.count)
    }

    var remaining: Int {
        progress.reduce(0) { $0 + max(0, required - $1.count) }
    }
}

/// 자동 분류의 신뢰도 기준
enum Strictness: String, CaseIterable, Identifiable, Sendable {
    case relaxed, normal, strict

    var id: String { rawValue }

    var threshold: Double {
        switch self {
        case .relaxed: 0.5
        case .normal: 0.65
        case .strict: 0.8
        }
    }

    var title: String {
        switch self {
        case .relaxed: String(localized: "Relaxed", comment: "Auto-classification strictness level")
        case .normal: String(localized: "Balanced", comment: "Auto-classification strictness level")
        case .strict: String(localized: "Strict", comment: "Auto-classification strictness level")
        }
    }

    var detail: String {
        switch self {
        case .relaxed: String(localized: "Sorts more photos automatically, but you'll fix more during review.")
        case .normal: String(localized: "Balances accuracy and the number of photos sorted.")
        case .strict: String(localized: "Only sorts photos the AI is sure about. You sort the rest yourself.")
        }
    }
}
