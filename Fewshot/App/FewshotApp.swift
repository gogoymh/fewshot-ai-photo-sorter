import SwiftData
import SwiftUI

@main
struct FewshotApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    private let env = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env.settings)
                .environment(env.library)
                .environment(env.modelStore)
                .environment(env.purchases)
                .environment(env.ads)
                .environment(env.engine)
                .environment(env.labels)
        }
        .modelContainer(env.modelContainer)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await env.purchases.refreshEntitlements() }
                env.engine.start()
            case .background:
                env.scheduleBackgroundClassification()
            default:
                break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppEnvironment.shared.registerBackgroundTasks()
        applyNavigationTitleFonts()
        return true
    }

    /// 내비게이션 제목도 SF Pro Expanded로 맞춘다. (Theme)
    private func applyNavigationTitleFonts() {
        let appearance = UINavigationBar.appearance()
        appearance.titleTextAttributes = [.font: UIFont.display(ofSize: 17)]
        appearance.largeTitleTextAttributes = [.font: UIFont.display(ofSize: 32)]
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == EmbeddingModelStore.sessionIdentifier else {
            completionHandler()
            return
        }
        AppEnvironment.shared.modelStore.backgroundCompletionHandler = completionHandler
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        let runtime = AppEnvironment.shared.runtime
        Task { await runtime.unload() }
    }
}
