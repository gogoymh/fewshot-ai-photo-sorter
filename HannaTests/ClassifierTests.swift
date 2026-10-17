import Foundation
import Testing
@testable import Hanna

struct ClassifierTests {
    private let cats = UUID()
    private let food = UUID()
    private let docs = UUID()

    /// 축 방향 기준 벡터에 작은 노이즈를 더한다.
    private func vector(axis: Int, dimension: Int = 16, noise: Float = 0.1, seed: Int) -> [Float] {
        var generator = SeededGenerator(seed: UInt64(seed + axis * 1000))
        return (0..<dimension).map { index in
            (index == axis ? 1 : 0) + Float.random(in: -noise...noise, using: &generator)
        }
    }

    private func samples(_ classID: UUID, axis: Int, count: Int) -> [Classifier.Sample] {
        (0..<count).map { .init(classID: classID, vector: vector(axis: axis, seed: $0)) }
    }

    @Test func predictsNearestClass() throws {
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 5) + samples(food, axis: 1, count: 5))
        let prediction = try #require(classifier.predict(vector(axis: 1, seed: 99)))
        #expect(prediction.classID == food)
        #expect(prediction.confidence > 0.9)
    }

    @Test func needsAtLeastTwoClasses() {
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 5))
        #expect(!classifier.canPredict)
        #expect(classifier.predict(vector(axis: 0, seed: 1)) == nil)
    }

    @Test func ambiguousInputHasLowConfidence() throws {
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 5) + samples(food, axis: 1, count: 5))
        var between = [Float](repeating: 0, count: 16)
        between[0] = 1
        between[1] = 1
        let prediction = try #require(classifier.predict(between))
        #expect(prediction.confidence < 0.65, "두 클래스 사이의 사진은 검수 대기열로 가면 안 된다")
    }

    @Test func largeClassDoesNotDominate() throws {
        // 고양이 샘플이 훨씬 많아도 음식 쪽 사진은 음식으로 분류해야 한다.
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 60) + samples(food, axis: 1, count: 3))
        let prediction = try #require(classifier.predict(vector(axis: 1, seed: 500)))
        #expect(prediction.classID == food)
    }

    @Test func batchMatchesSinglePredictions() {
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 5) + samples(food, axis: 1, count: 5) + samples(docs, axis: 2, count: 5))
        let queries = [vector(axis: 2, seed: 7), vector(axis: 0, seed: 8), vector(axis: 1, seed: 9)]
        let batch = classifier.predict(batch: queries)
        #expect(batch.map(\.?.classID) == [docs, cats, food])
        for (query, result) in zip(queries, batch) {
            let single = classifier.predict(query)
            #expect(single?.classID == result?.classID)
            #expect(abs((single?.confidence ?? 0) - (result?.confidence ?? 1)) < 1e-6)
        }
    }

    @Test func wrongDimensionIsIgnored() {
        let classifier = Classifier(samples: samples(cats, axis: 0, count: 3) + samples(food, axis: 1, count: 3))
        let results = classifier.predict(batch: [[1, 2, 3], vector(axis: 0, seed: 3)])
        #expect(results[0] == nil)
        #expect(results[1]?.classID == cats)
    }

    @Test func moreSamplesImproveSeparation() throws {
        // 노이즈가 큰 데이터에서 샘플이 늘면 정확도가 올라가야 한다. (README 6번)
        func accuracy(samplesPerClass: Int) -> Double {
            let training = (0..<samplesPerClass).flatMap { index -> [Classifier.Sample] in
                [.init(classID: cats, vector: vector(axis: 0, noise: 0.6, seed: index)),
                 .init(classID: food, vector: vector(axis: 1, noise: 0.6, seed: index))]
            }
            let classifier = Classifier(samples: training)
            let tests = (1000..<1040).map { vector(axis: $0 % 2, noise: 0.6, seed: $0) }
            let correct = zip(tests, classifier.predict(batch: tests)).filter { pair in
                pair.1?.classID == (pair.0[0] > pair.0[1] ? cats : food)
            }
            return Double(correct.count) / Double(tests.count)
        }
        #expect(accuracy(samplesPerClass: 30) >= accuracy(samplesPerClass: 2))
    }
}

struct ActivationStatusTests {
    @Test func readyWhenEveryClassHasEnoughSamples() {
        let a = UUID(), b = UUID()
        let status = ActivationStatus(required: 5, progress: [.init(classID: a, count: 5), .init(classID: b, count: 7)])
        #expect(status.isReady)
        #expect(status.remaining == 0)
        #expect(status.fraction == 1)
    }

    @Test func notReadyWithOneClassShort() {
        let status = ActivationStatus(required: 5, progress: [.init(classID: UUID(), count: 5), .init(classID: UUID(), count: 2)])
        #expect(!status.isReady)
        #expect(status.remaining == 3)
        #expect(status.fraction == 0.7)
    }

    @Test func notReadyWithSingleClass() {
        let status = ActivationStatus(required: 1, progress: [.init(classID: UUID(), count: 10)])
        #expect(!status.isReady)
    }
}

struct UtilityTests {
    @Test func vectorRoundTrip() {
        let vector: [Float] = [0.25, -1.5, 3.75, 0]
        #expect(VectorCoding.decode(VectorCoding.encode(vector)) == vector)
    }

    @Test func videoFrameTimes() {
        #expect(PhotoLibrary.frameTimes(duration: 2.4, maxFrames: 4).count == 2)
        let long = PhotoLibrary.frameTimes(duration: 60, maxFrames: 4)
        #expect(long.count == 4)
        #expect(long.allSatisfy { $0 > 0 && $0 < 60 })
        #expect(PhotoLibrary.frameTimes(duration: 0, maxFrames: 4) == [0])
    }

    @Test func settingsDefaultsAndFreePendingLimit() {
        let defaults = UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        // 예전 버전의 하루 사용량 기록은 읽을 때 지운다.
        defaults.set(42, forKey: "autoClassifiedCount")
        let settings = AppSettings(defaults: defaults)
        #expect(defaults.object(forKey: "autoClassifiedCount") == nil)
        #expect(settings.minSamplesPerClass == AppConfig.Classification.defaultMinSamplesPerClass)
        #expect(settings.albumSyncEnabled)
        #expect(settings.seenTutorialVersion < TutorialCenter.version)
        #expect(AppConfig.Free.pendingRefillBatch > 0)
        #expect(AppConfig.Free.pendingRefillBatch < AppConfig.Free.maxPendingReview)
    }

    @Test func strictnessThresholdsAreOrdered() {
        #expect(Strictness.relaxed.threshold < Strictness.normal.threshold)
        #expect(Strictness.normal.threshold < Strictness.strict.threshold)
    }
}

/// 재현 가능한 난수 (SplitMix64)
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
