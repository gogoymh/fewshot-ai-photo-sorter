import Foundation
import Testing
import UIKit
@testable import Fewshot

/// 실제 embeddinggemma-2 모델로 few-shot 분류 정확도를 잰다.
///
/// 모델과 샘플 폴더가 있을 때만 돈다:
/// ```
/// TEST_RUNNER_FEWSHOT_MODEL_PATH=/path/embeddinggemma-2-text-vision-440m.litertlm \
/// TEST_RUNNER_FEWSHOT_SAMPLES_DIR=/path/samples \
/// xcodebuild test -scheme Fewshot -only-testing:FewshotTests/EmbeddingIntegrationTests ...
/// ```
/// 샘플 폴더에는 클래스별 하위 폴더(예: landscape/, document/)에 JPEG를 넣는다.
struct EmbeddingIntegrationTests {
    nonisolated private static let environment = ProcessInfo.processInfo.environment
    nonisolated private static let modelPath = environment["FEWSHOT_MODEL_PATH"]
    nonisolated private static let samplesDir = environment["FEWSHOT_SAMPLES_DIR"]

    @Test(.enabled(if: modelPath != nil && samplesDir != nil), .timeLimit(.minutes(15)))
    func fewShotAccuracyImprovesWithSamples() async throws {
        let cacheDirectory = Self.environment["FEWSHOT_CACHE_DIR"].map { URL(fileURLWithPath: $0) }
        let runtime = EmbeddingRuntime(modelURL: URL(fileURLWithPath: try #require(Self.modelPath)), cacheDirectory: cacheDirectory)
        let root = URL(fileURLWithPath: try #require(Self.samplesDir))
        let classNames = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { !$0.hasPrefix(".") }
            .sorted()
        #expect(classNames.count >= 2)

        var classIDs: [String: UUID] = [:]
        var embedded: [String: [[Float]]] = [:]
        var durations: [Double] = []

        for name in classNames {
            classIDs[name] = UUID()
            let folder = root.appendingPathComponent(name)
            var files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { $0.lowercased().hasSuffix(".jpg") }
                .sorted()
            var generator = SeededGenerator(seed: 42)
            files.shuffle(using: &generator)
            for file in files {
                let data = try Self.preprocess(folder.appendingPathComponent(file))
                let start = Date()
                let vector = try await runtime.embed(images: [data])
                durations.append(Date().timeIntervalSince(start))
                #expect(vector.count == 768)
                embedded[name, default: []].append(vector)
            }
        }

        // 클래스마다 앞 5장은 학습 후보, 나머지는 공통 평가셋
        let holdout = 5
        let testSet: [(String, [Float])] = classNames.flatMap { name in
            (embedded[name] ?? []).dropFirst(holdout).map { (name, $0) }
        }
        #expect(!testSet.isEmpty)

        var report: [String: Any] = [
            "classes": classNames.map { "\($0): \(embedded[$0]?.count ?? 0)" },
            "testCount": testSet.count,
            "meanEmbedSeconds": durations.reduce(0, +) / Double(max(1, durations.count)),
        ]
        var accuracies: [Int: Double] = [:]
        for shots in [1, 3, 5] {
            let samples = classNames.flatMap { name in
                (embedded[name] ?? []).prefix(shots).map { Classifier.Sample(classID: classIDs[name]!, vector: $0) }
            }
            let classifier = Classifier(samples: samples)
            let predictions = classifier.predict(batch: testSet.map(\.1))
            let correct = zip(testSet, predictions).filter { classIDs[$0.0.0] == $0.1?.classID }.count
            let accuracy = Double(correct) / Double(testSet.count)
            let confident = predictions.compactMap { $0 }.filter { $0.confidence >= Strictness.normal.threshold }
            let confidentCorrect = zip(testSet, predictions).filter { pair in
                guard let prediction = pair.1, prediction.confidence >= Strictness.normal.threshold else { return false }
                return classIDs[pair.0.0] == prediction.classID
            }.count
            accuracies[shots] = accuracy
            report["shots\(shots)"] = [
                "accuracy": accuracy,
                "autoClassifiedRatio": Double(confident.count) / Double(testSet.count),
                "autoClassifiedPrecision": confident.isEmpty ? 0 : Double(confidentCorrect) / Double(confident.count),
            ]
        }

        if let reportPath = Self.environment["FEWSHOT_REPORT_PATH"] {
            let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: reportPath))
        }

        #expect((accuracies[5] ?? 0) >= 0.8, "클래스당 5장이면 80% 이상 맞혀야 한다: \(report)")
        #expect((accuracies[5] ?? 0) >= (accuracies[1] ?? 0), "샘플이 많을수록 정확도가 떨어지면 안 된다")
        await runtime.unload()
    }

    /// 앱과 같은 전처리: 긴 변 768px로 줄여 JPEG로
    private static func preprocess(_ url: URL) throws -> Data {
        let image = try #require(UIImage(contentsOfFile: url.path))
        let side = AppConfig.Model.inputImageMaxSide
        let scale = min(1, side / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return try #require(resized.jpegData(compressionQuality: 0.85))
    }
}
