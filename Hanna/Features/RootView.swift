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
    @State private var tab = Tab.labeling

    enum Tab: Hashable {
        case labeling, review, gallery, settings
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
            GalleryView()
                .tabItem { Label("Gallery", systemImage: "photo.on.rectangle") }
                .tag(Tab.gallery)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .onChange(of: tab) { _, newTab in
            if newTab == .review, engine.pendingReviewCount < 10 {
                engine.start()
            }
        }
    }
}
