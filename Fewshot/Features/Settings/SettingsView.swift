import Photos
import SwiftData
import StoreKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PurchaseManager.self) private var purchases
    @Environment(ClassificationEngine.self) private var engine
    @Environment(EmbeddingModelStore.self) private var modelStore
    @Environment(LabelStore.self) private var labels
    @Environment(AdManager.self) private var ads
    @Environment(PhotoLibrary.self) private var library
    @Environment(TutorialCenter.self) private var tutorial
    @Query private var classes: [PhotoClass]

    @State private var showPaywall = false
    @State private var showManageSubscriptions = false
    @State private var confirmReset = false
    @State private var confirmDeleteModel = false
    @State private var stats: LabelStore.ReviewStats?
    @State private var labeledTotal = 0

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                proSection

                Section {
                    Button {
                        tutorial.start()
                    } label: {
                        Label("Show Tutorial", systemImage: "questionmark.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .tutorialTarget(.tutorialRow)
                    .accessibilityIdentifier("settings.tutorial")
                }

                Section {
                    NavigationLink {
                        ClassListView()
                    } label: {
                        LabeledContent("Classes", value: classes.count.formatted())
                    }
                    Stepper(value: $settings.minSamplesPerClass, in: AppConfig.Classification.minSamplesRange) {
                        LabeledContent("Samples to start auto-sorting", value: String(localized: "\(settings.minSamplesPerClass) per class"))
                    }
                    Picker("Auto-sorting strictness", selection: $settings.strictness) {
                        ForEach(Strictness.allCases) { Text(verbatim: $0.title).tag($0) }
                    }
                    .onChange(of: settings.strictness) { engine.recomputePredictions() }
                } header: {
                    Text("Sorting")
                } footer: {
                    Text(verbatim: settings.strictness.detail)
                }

                Section {
                    ModelDownloadCard()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    if modelStore.isReady {
                        Button {
                            engine.isRunning ? engine.stop() : engine.start()
                        } label: {
                            if engine.isRunning {
                                Label("Stop auto-sorting", systemImage: "stop.circle")
                            } else {
                                Label("Auto-sort now", systemImage: "sparkles")
                            }
                        }
                        // 무료 플랜에서 오늘 한도를 다 썼으면 눌러도 분류하지 않으므로 끈다.
                        .disabled(!engine.isRunning && (!engine.canRun || engine.autoSortsLeftToday == 0))
                        Button("Delete Model", role: .destructive) { confirmDeleteModel = true }
                    }
                } header: {
                    Text("AI Model")
                } footer: {
                    Text("The google/embeddinggemma-2 model turns each photo into an embedding and compares it with the samples you sorted. Everything runs on your device.")
                }

                Section {
                    Toggle("Sync to Photos albums", isOn: $settings.albumSyncEnabled)
                        .tint(Theme.toggleOn)
                        .onChange(of: settings.albumSyncEnabled) { _, enabled in
                            if enabled { Task { await labels.syncAllAlbums() } }
                        }
                } header: {
                    Text("Photos App")
                } footer: {
                    Text("Creates an album for each class and adds your sorted photos to it. Original photos are never moved or deleted.")
                }

                Section("Statistics") {
                    LabeledContent("Sorted photos", value: labeledTotal.formatted())
                    // 무료 플랜은 오늘 AI가 자동으로 분류한 장수를 하루 한도와 함께 보여 준다.
                    if engine.autoSortsLeftToday != nil {
                        LabeledContent(
                            "Auto-sorted today",
                            value: "\(engine.autoSortedToday.formatted()) / \(engine.freeAutoSortLimit.formatted())"
                        )
                        .accessibilityIdentifier("settings.autoSortedToday")
                    }
                    LabeledContent("Waiting for review", value: engine.pendingReviewCount.formatted())
                    if let accuracy = stats?.accuracy {
                        LabeledContent("Recent review accuracy", value: accuracy.formatted(.percent.precision(.fractionLength(0))))
                    }
                }

                // 광고가 나오지 않을 때 원인을 기기에서 확인한다. 아래 버전 줄을 7번 누르면 보이고, 번역하지 않는다.
                if ads.showsErrorDetail {
                    Section {
                        Text(verbatim: ads.diagnostics)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .accessibilityIdentifier("settings.adDiagnostics")
                    } header: {
                        Text(verbatim: "Ads")
                    }
                }

                Section("Privacy") {
                    if library.isLimited {
                        Button("Change Selected Photos") { presentLimitedPicker() }
                    }
                    if ads.privacyOptionsRequired {
                        Button("Ad Privacy Settings") { Task { await ads.presentPrivacyOptions() } }
                    }
                    Button("Erase All Sorting Data", role: .destructive) { confirmReset = true }
                }

                Section {
                    Link(destination: AppConfig.Links.support) {
                        Label("Help & Support", systemImage: "questionmark.bubble")
                    }
                    Link(destination: AppConfig.Links.privacyPolicy) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: AppConfig.Links.termsOfUse) {
                        Label("Terms of Use", systemImage: "doc.text")
                    }
                    LabeledContent("Version", value: Bundle.main.appVersion)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 7) { ads.toggleErrorDetail() }
                        .accessibilityIdentifier("settings.version")
                    LabeledContent("Embedding model", value: "EmbeddingGemma 2 · Apache 2.0")
                } footer: {
                    // 가짜연구소 No-More-Slops 활동 결과물 표시 (Acknowledgement)
                    Text("This app was made as part of the Pseudo Lab No-More-Slops group.")
                }
            }
            .navigationTitle("Settings")
            .onAppear(perform: refreshStats)
            .onChange(of: engine.labelsVersion) { refreshStats() }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .confirmationDialog("Erase all sorting data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { labels.resetAllRecords() }
            } message: {
                Text("Your sorted samples, AI suggestions, and embedding cache will be erased. Your classes and Photos albums stay.")
            }
            .confirmationDialog("Delete the AI model?", isPresented: $confirmDeleteModel, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    engine.stop()
                    modelStore.deleteModel()
                }
            } message: {
                Text("Frees up \(ModelDownloadCard.sizeText). You'll need to download it again to use auto-sorting.")
            }
        }
    }

    @ViewBuilder
    private var proSection: some View {
        Section {
            if purchases.isPro {
                Label("Pro is active", systemImage: "checkmark.seal.fill")
                // 구독 해지·변경 (TestFlight 구독은 iPhone 설정에서 관리할 수 없어 앱 안에서 띄워야 한다)
                if purchases.hasSubscription {
                    Button("Manage Subscription") { showManageSubscriptions = true }
                        .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
                }
            } else {
                Button {
                    showPaywall = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.stack")
                            .font(.title3.weight(.light))
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Upgrade to Pro").font(.display(.subheadline))
                            Text("No ads · Unlimited classes · Unlimited auto-sorting")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.upgrade")
            }
            Button("Restore Purchases") { Task { await purchases.restore() } }
        }
    }

    private func refreshStats() {
        stats = labels.recentReviewStats()
        labeledTotal = engine.labeledCounts().values.reduce(0, +)
    }

    private func presentLimitedPicker() {
        guard let controller = AdManager.topViewController() else { return }
        PHPhotoLibraryLimitedPicker.present(from: controller)
    }
}

private extension Bundle {
    var appVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
