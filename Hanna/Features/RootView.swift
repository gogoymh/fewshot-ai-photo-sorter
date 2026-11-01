import SwiftUI

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PurchaseManager.self) private var purchases
    @Environment(AdManager.self) private var ads
    @Environment(ClassificationEngine.self) private var engine

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                MainTabView()
                    .task(id: AdsTrigger(isPro: purchases.isPro, introduced: settings.hasIntroducedAds)) {
                        if purchases.isPro {
                            ads.discardAll()
                            // 쌓여 있던 검토 대기는 바로 확정하고, 남은 사진 전체를 분류한다.
                            engine.restartForPro()
                        } else if settings.hasIntroducedAds {
                            await ads.startIfNeeded(isPro: false)
                        }
                    }
                    .onAppear { engine.start() }
            } else {
                OnboardingView()
            }
        }
        .animation(.default, value: settings.hasCompletedOnboarding)
    }

    private struct AdsTrigger: Equatable {
        let isPro: Bool
        let introduced: Bool
    }
}

struct MainTabView: View {
    @Environment(ClassificationEngine.self) private var engine
    @Environment(AppSettings.self) private var settings
    @State private var tab = Tab.labeling
    @State private var tutorial = TutorialCenter()

    enum Tab: Hashable {
        case labeling, review, camera, gallery, settings
    }

    var body: some View {
        TabView(selection: $tab) {
            SwipeDeckView(mode: .labeling)
                .tabItem { Label("Sort", systemImage: "square.stack.fill") }
                .tag(Tab.labeling)
            SwipeDeckView(mode: .review)
                .tabItem { Label("Review", systemImage: "checkmark.seal.fill") }
                .badge(engine.pendingReviewCount)
                .tag(Tab.review)
            CameraTabView()
                .tabItem { Label("Camera", systemImage: "camera.fill") }
                .tag(Tab.camera)
            GalleryView()
                .tabItem { Label("Gallery", systemImage: "photo.on.rectangle") }
                .tag(Tab.gallery)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .environment(tutorial)
        .overlay {
            if tutorial.isRunning {
                TutorialOverlay(onFinish: finishTutorial)
                    .environment(tutorial)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: tutorial.isRunning)
        .onChange(of: tab) { _, newTab in
            if newTab == .review, engine.pendingReviewCount < 10 {
                engine.start()
            }
        }
        // 단계마다 설명할 화면이 있는 탭으로 넘어간다.
        .onChange(of: tutorial.index) { _, _ in
            if let step = tutorial.step { tab = step.tab }
        }
        .task {
            // 처음(또는 안내가 바뀐 뒤 처음) 한 번은 화면이 자리 잡은 뒤 자동으로 안내한다.
            guard settings.seenTutorialVersion < TutorialCenter.version else {
                settings.hasIntroducedAds = true
                return
            }
            try? await Task.sleep(for: .seconds(0.6))
            tutorial.start()
        }
    }

    private func finishTutorial() {
        settings.seenTutorialVersion = TutorialCenter.version
        tutorial.stop()
        tab = .labeling
        // 첫 실행 안내를 끝내거나 건너뛰면 광고 동의와 추적 허용(ATT)을 묻는다.
        // 사진 권한이나 분류 여부와 상관없이 뜨게 해서, 심사에서 ATT 요청을 항상 찾을 수 있게 한다. (가이드라인 2.1, 2026-10-30)
        settings.hasIntroducedAds = true
    }
}
