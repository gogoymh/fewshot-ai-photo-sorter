import BackgroundTasks
import Foundation
import OSLog
import SwiftData

/// 앱 전체에서 공유하는 서비스 묶음
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let modelContainer: ModelContainer
    let settings: AppSettings
    let library: PhotoLibrary
    let modelStore: EmbeddingModelStore
    let runtime: EmbeddingRuntime
    let purchases: PurchaseManager
    let ads: AdManager
    let albumSync: AlbumSync
    let engine: ClassificationEngine
    let labels: LabelStore

    private let logger = Logger(subsystem: AppConfig.bundleID, category: "App")

    private init() {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        do {
            let configuration = ModelConfiguration(isStoredInMemoryOnly: isTesting)
            modelContainer = try ModelContainer(for: PhotoClass.self, AssetRecord.self, configurations: configuration)
        } catch {
            fatalError("데이터 저장소를 열 수 없어요: \(error)")
        }

        settings = AppSettings()
        library = PhotoLibrary()
        modelStore = EmbeddingModelStore()
        runtime = EmbeddingRuntime()
        purchases = PurchaseManager()
        ads = AdManager()
        albumSync = AlbumSync(settings: settings)
        engine = ClassificationEngine(
            context: modelContainer.mainContext, library: library, modelStore: modelStore,
            runtime: runtime, settings: settings, purchases: purchases
        )
        labels = LabelStore(context: modelContainer.mainContext, albumSync: albumSync, engine: engine)
        engine.autoApply = { [weak labels] limit in labels?.autoApplyPredictions(limit: limit) }
    }

    // MARK: - 백그라운드 자동 분류 (Pro)

    func registerBackgroundTasks() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: AppConfig.backgroundTaskID, using: nil) { task in
            nonisolated(unsafe) let processingTask = task
            Task { @MainActor in
                await AppEnvironment.shared.handleBackgroundClassification(processingTask)
            }
        }
    }

    private func handleBackgroundClassification(_ task: BGTask) async {
        let work = Task { await engine.runToCompletion() }
        task.expirationHandler = { @Sendable in work.cancel() }
        await work.value
        task.setTaskCompleted(success: !work.isCancelled)
        scheduleBackgroundClassification()
    }

    /// 충전 중일 때 남은 사진을 자동 분류하도록 예약한다.
    func scheduleBackgroundClassification() {
        guard purchases.isPro, engine.canRun else { return }
        let request = BGProcessingTaskRequest(identifier: AppConfig.backgroundTaskID)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.info("백그라운드 작업 예약 실패: \(error.localizedDescription)")
        }
    }
}
