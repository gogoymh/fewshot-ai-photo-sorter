import Foundation
import Observation
import OSLog

/// 임베딩 모델 파일(.litertlm) 다운로드와 보관.
/// 앱이 백그라운드로 가도 내려받기가 이어지도록 백그라운드 URLSession을 쓴다.
@Observable
final class EmbeddingModelStore: NSObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(progress: Double)
        case ready
        case failed(String)
    }

    private(set) var state: State = .notDownloaded

    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored var backgroundCompletionHandler: (() -> Void)?
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.bundleID, category: "ModelStore")

    static var sessionIdentifier: String { "\(AppConfig.bundleID).model-download" }

    override init() {
        super.init()
        state = Self.isModelPresent ? .ready : .notDownloaded

        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)

        // 이전 실행에서 이어지는 다운로드가 있으면 상태를 맞춘다.
        Task { [weak self, session] in
            let tasks = await session?.allTasks ?? []
            guard let self, tasks.contains(where: { $0.state == .running }), self.state != .ready else { return }
            self.state = .downloading(progress: 0)
        }
    }

    var isReady: Bool { state == .ready }

    var modelPath: String { Self.modelURL.path }

    nonisolated static var modelURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(AppConfig.Model.fileName)
    }

    nonisolated static var isModelPresent: Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: modelURL.path),
              let size = attributes[.size] as? Int64 else { return false }
        return size == AppConfig.Model.expectedBytes
    }

    func startDownload() {
        if case .downloading = state { return }
        guard !Self.isModelPresent else {
            state = .ready
            return
        }
        state = .downloading(progress: 0)
        let task = session.downloadTask(with: AppConfig.Model.downloadURL)
        task.countOfBytesClientExpectsToReceive = AppConfig.Model.expectedBytes
        task.resume()
    }

    func cancelDownload() {
        session.getAllTasks { tasks in tasks.forEach { $0.cancel() } }
        state = Self.isModelPresent ? .ready : .notDownloaded
    }

    func deleteModel() {
        try? FileManager.default.removeItem(at: Self.modelURL)
        state = .notDownloaded
    }

    /// 다운로드 완료 파일을 모델 위치로 옮긴다. 델리게이트 콜백 안에서 바로 불러야 한다.
    nonisolated private static func install(from location: URL) throws {
        let destination = modelURL
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: location, to: destination)

        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = destination
        try url.setResourceValues(values)

        guard isModelPresent else {
            try? fileManager.removeItem(at: destination)
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}

extension EmbeddingModelStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : AppConfig.Model.expectedBytes
        let progress = min(1, Double(totalBytesWritten) / Double(expected))
        Task { @MainActor in self.state = .downloading(progress: progress) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let result: State
        if !(200..<300).contains(status) {
            result = .failed(String(localized: "Server error (\(status))"))
        } else {
            do {
                try Self.install(from: location)
                result = .ready
            } catch {
                result = .failed(String(localized: "The model file is damaged. Please download it again."))
            }
        }
        Task { @MainActor in self.state = result }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        let message = error.localizedDescription
        Task { @MainActor in
            if Self.isModelPresent {
                self.state = .ready
            } else if cancelled {
                self.state = .notDownloaded
            } else {
                self.logger.error("모델 다운로드 실패: \(message)")
                self.state = .failed(message)
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.backgroundCompletionHandler?()
            self.backgroundCompletionHandler = nil
        }
    }
}
