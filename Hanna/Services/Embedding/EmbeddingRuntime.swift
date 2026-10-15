import Foundation
import LiteRTLM
import OSLog

/// google/embeddinggemma-2 (LiteRT 변환본)로 사진/동영상 임베딩을 계산한다.
/// 엔진은 처음 쓸 때 올리고, 메모리 경고가 오면 내린다.
actor EmbeddingRuntime {
    enum RuntimeError: LocalizedError {
        case modelMissing
        case emptyInput
        case emptyEmbedding

        var errorDescription: String? {
            switch self {
            case .modelMissing: String(localized: "The AI model file is missing.")
            case .emptyInput: String(localized: "Couldn't load the photo.")
            case .emptyEmbedding: String(localized: "The AI returned an empty result.")
            }
        }
    }

    private let logger = Logger(subsystem: AppConfig.bundleID, category: "EmbeddingRuntime")
    private let modelURL: URL
    /// XNNPack 가중치/GPU 프로그램 캐시 위치. nil이면 캐시를 쓰지 않는다.
    private let cacheDirectory: URL?
    private var engine: EmbeddingEngine?
    private(set) var backendDescription: String?

    init(modelURL: URL = EmbeddingModelStore.modelURL, cacheDirectory: URL? = EmbeddingRuntime.defaultCacheDirectory) {
        self.modelURL = modelURL
        self.cacheDirectory = cacheDirectory
    }

    static var defaultCacheDirectory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("litert", isDirectory: true)
    }

    /// 이미지(JPEG) 여러 장을 하나의 임베딩으로 만든다.
    /// 사진은 1장, 동영상은 프레임 여러 장을 한 입력으로 넣는다.
    func embed(images: [Data]) async throws -> [Float] {
        guard !images.isEmpty else { throw RuntimeError.emptyInput }
        let engine = try await loadedEngine()
        let options = EmbeddingOptions(normalize: true)

        do {
            let response = try await engine.computeEmbedding(contents: images.map { .imageData($0) }, options: options)
            guard !response.embedding.isEmpty else { throw RuntimeError.emptyEmbedding }
            return response.embedding
        } catch where images.count > 1 {
            // 여러 이미지를 한 번에 못 넣으면 프레임별 임베딩의 평균을 쓴다.
            logger.info("다중 프레임 입력 실패, 프레임별 평균으로 대체: \(error.localizedDescription)")
            var sum: [Float] = []
            for image in images {
                let vector = try await engine.computeEmbedding(contents: [.imageData(image)], options: options).embedding
                if sum.isEmpty { sum = vector } else { for i in sum.indices { sum[i] += vector[i] } }
            }
            guard !sum.isEmpty else { throw RuntimeError.emptyEmbedding }
            return Classifier.normalized(sum)
        }
    }

    func unload() async {
        await engine?.close()
        engine = nil
        backendDescription = nil
    }

    private static let noCache = ":nocache"
    private static let initMarkerName = ".initializing"
    private static let cacheDisabledKey = "litertCacheDisabled"

    /// XNNPack 가중치 캐시는 두 번째 실행부터 엔진 로딩을 크게 줄여 준다.
    /// 다만 캐시를 만드는 중 엔진이 비정상 종료된 적이 있으면 캐시를 지우고 이후로는 쓰지 않는다.
    private func prepareCacheDirectory() -> String {
        guard let cacheDirectory else { return Self.noCache }
        let fileManager = FileManager.default
        let marker = cacheDirectory.appendingPathComponent(Self.initMarkerName)
        if fileManager.fileExists(atPath: marker.path) {
            logger.error("이전 엔진 초기화가 비정상 종료됨. 가중치 캐시를 지우고 끈다.")
            try? fileManager.removeItem(at: cacheDirectory)
            UserDefaults.standard.set(true, forKey: Self.cacheDisabledKey)
        }
        if UserDefaults.standard.bool(forKey: Self.cacheDisabledKey) { return Self.noCache }
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        return cacheDirectory.path
    }

    private func loadedEngine() async throws -> EmbeddingEngine {
        if let engine { return engine }
        guard FileManager.default.fileExists(atPath: modelURL.path) else { throw RuntimeError.modelMissing }

        let modelPath = modelURL.path
        let cacheDir = prepareCacheDirectory()
        // 초기화 도중 네이티브 크래시가 나면 표시 파일이 남는다. 다음 실행에서 캐시를 끈다.
        let marker = cacheDirectory?.appendingPathComponent(Self.initMarkerName)
        if let marker, cacheDir != Self.noCache {
            FileManager.default.createFile(atPath: marker.path, contents: nil)
        }
        defer {
            if let marker { try? FileManager.default.removeItem(at: marker) }
        }

        #if targetEnvironment(simulator)
        let backends: [Backend] = [.cpu()]
        #else
        let backends: [Backend] = [.gpu, .cpu()]
        #endif

        var lastError: (any Error)?
        for backend in backends {
            let config = EmbeddingEngineConfig(
                modelPath: modelPath,
                backend: backend,
                visionBackend: backend,
                cacheDir: cacheDir
            )
            let candidate = EmbeddingEngine(config: config)
            do {
                try await candidate.initialize()
                engine = candidate
                backendDescription = backend.rawValue.uppercased()
                logger.info("임베딩 엔진 준비 완료 (\(backend.rawValue))")
                return candidate
            } catch {
                logger.error("임베딩 엔진 초기화 실패 (\(backend.rawValue)): \(error.localizedDescription)")
                lastError = error
            }
        }
        throw lastError ?? RuntimeError.modelMissing
    }
}
