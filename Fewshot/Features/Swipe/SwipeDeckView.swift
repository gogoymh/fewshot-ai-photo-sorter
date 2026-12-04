import Photos
import SwiftData
import SwiftUI

/// 틴더처럼 한 장씩 넘기는 덱 화면. 분류 탭과 검수 탭이 함께 쓴다.
struct SwipeDeckView: View {
    let mode: DeckMode

    @Environment(PhotoLibrary.self) private var library
    @Environment(LabelStore.self) private var labels
    @Environment(AdManager.self) private var ads
    @Environment(PurchaseManager.self) private var purchases
    @Environment(ClassificationEngine.self) private var engine
    @Environment(EmbeddingModelStore.self) private var modelStore
    @Environment(AppSettings.self) private var settings

    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var deck: DeckModel?
    @State private var dragOffset: CGFloat = 0
    @State private var stamp: Stamp?
    @State private var isAnimating = false
    @State private var cardHeight: CGFloat = 500
    @State private var showClassEditor = false
    @State private var showPaywall = false
    @State private var showSorted = false
    @State private var showJump = false
    @State private var counts: [UUID: Int] = [:]
    @Environment(TutorialCenter.self) private var tutorial: TutorialCenter?
    @State private var reviewStats: LabelStore.ReviewStats?

    private enum Stamp: Equatable {
        case photoClass(PhotoClass)
        case skip
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                statusHeader
                    .tutorialTarget(mode == .labeling ? .status : nil)
                cardArea
                    .tutorialTarget(mode == .labeling ? .card : nil)
                controls
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .navigationTitle(mode == .labeling ? Text("Manual") : Text("Auto"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .task {
            if deck == nil {
                let model = DeckModel(mode: mode, library: library, labels: labels, ads: ads, purchases: purchases)
                model.reload()
                deck = model
            }
            refreshStats()
        }
        .onChange(of: library.changeToken) { deck?.libraryChanged() }
        .onChange(of: engine.predictionsVersion) {
            deck?.predictionsChanged()
            if deck?.isExhausted == true { deck?.fill() }
        }
        .onChange(of: engine.labelsVersion) { refreshStats() }
        // 튜토리얼이 오른쪽 위 'N장 분류됨' 버튼이 있을 때만 그 자리를 짚도록 알려 준다.
        .onChange(of: counts, initial: true) { _, counts in
            if mode == .labeling { tutorial?.hasSortedPhotos = counts.values.reduce(0, +) > 0 }
        }
        .onChange(of: engine.returnedToSortVersion) { deck?.returnUnhandledToDeck() }
        .onChange(of: settings.minSamplesPerClass) { refreshStats() }
        .sheet(isPresented: $showClassEditor) { ClassEditorView(photoClass: nil) }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .sheet(isPresented: $showSorted) { GalleryView(initialFilter: .sorted, isSheet: true) }
        .sheet(isPresented: $showJump) {
            JumpToDateView(current: deck?.top?.asset?.creationDate) { date in
                // 고른 날의 끝까지 포함해서, 그날 또는 그 이전에 찍은 사진부터 보여 준다.
                let dayEnd = Calendar.current.dateInterval(of: .day, for: date)?.end ?? date
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    deck?.jump(to: library.index(ofFirstAssetOnOrBefore: dayEnd))
                }
            }
        }
    }

    // MARK: - 상단 상태

    @ViewBuilder
    private var statusHeader: some View {
        let activation = engine.activationStatus()
        switch mode {
        case .labeling:
            // '선택한 사진만 허용'이면 보관함 일부만 분류된다는 것을 계속 알려 준다.
            if library.isLimited {
                LimitedAccessBanner()
            }
            if !modelStore.isReady {
                ModelDownloadCard(compact: true)
            } else if !activation.isReady {
                ActivationBanner(activation: activation)
            } else {
                EngineStatusBanner(onUpgrade: { showPaywall = true })
            }
        case .review:
            if activation.isReady, modelStore.isReady {
                // 오늘 한도를 다 쓰면 여기서 보상형 광고를 보고 AI 분류를 이어 간다. 분류 탭에는 사진 사이 광고만 나온다.
                EngineStatusBanner(stats: reviewStats, offersRewarded: true, onUpgrade: { showPaywall = true })
            }
        }
    }

    // MARK: - 카드

    private var cardArea: some View {
        GeometryReader { geometry in
            ZStack {
                if let deck {
                    if deck.cards.isEmpty {
                        emptyState
                    } else {
                        ForEach(Array(deck.cards.prefix(2).enumerated()).reversed(), id: \.element.id) { index, card in
                            cardView(card, isTop: index == 0)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .scaleEffect(index == 0 ? 1 : 0.94)
                                .offset(y: index == 0 ? dragOffset : 14)
                                .opacity(index == 0 ? 1 : 0.9)
                                .overlay { if index == 0 { stampOverlay(for: card) } }
                                // 광고 카드는 UIKit 뷰라 드래그를 광고 뷰 안에서 받는다. (NativeAdCardView)
                                .gesture(index == 0 && !card.isNativeAd ? dragGesture(for: card) : nil)
                                .accessibilityIdentifier(index == 0 ? "deck.top" : "deck.next")
                                .zIndex(index == 0 ? 1 : 0)
                                .allowsHitTesting(index == 0)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .onAppear { cardHeight = geometry.size.height }
            .onChange(of: geometry.size.height) { _, height in cardHeight = height }
        }
    }

    @ViewBuilder
    private func cardView(_ card: DeckCard, isTop: Bool) -> some View {
        switch card {
        case .photo(let asset, _):
            PhotoCardView(asset: asset, isTop: isTop)
        case .ad(_, let ad):
            NativeAdCardView(
                ad: ad,
                isActive: isTop,
                onDragChanged: dragChanged,
                onDragEnded: { dragEnded(card, translation: $0, predictedEnd: $1) }
            )
        case .promo:
            PromoCardView(onUpgrade: { showPaywall = true })
        }
    }

    @ViewBuilder
    private func stampOverlay(for card: DeckCard) -> some View {
        let dragProgress = min(1, max(0, -dragOffset / 110))
        ZStack {
            if let stamp {
                stampLabel(stamp, prediction: card.prediction)
                    .transition(.scale(scale: 1.4).combined(with: .opacity))
            } else if dragProgress > 0.05, !card.isAd {
                stampLabel(mode == .review ? reviewStamp(card) : .skip, prediction: card.prediction)
                    .opacity(dragProgress)
                    .scaleEffect(0.85 + 0.15 * dragProgress)
            }
        }
        .allowsHitTesting(false)
    }

    private func reviewStamp(_ card: DeckCard) -> Stamp {
        guard let id = card.prediction?.classID, let photoClass = classes.first(where: { $0.id == id }) else { return .skip }
        return .photoClass(photoClass)
    }

    /// 분류가 정해지는 순간 카드 위에 찍히는 표시. 사진 위에 올라가므로 화면 모드와 상관없이 검은 판에 흰 글자로 쓴다.
    private func stampLabel(_ stamp: Stamp, prediction: DeckPrediction?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: 10) {
            switch stamp {
            case .photoClass(let photoClass):
                ClassGlyph(photoClass)
                Text(verbatim: photoClass.name)
            case .skip:
                Image(systemName: "arrow.up")
                Text("Skip", comment: "Stamp shown on a card being skipped")
            }
        }
        .font(.display(.title2))
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(shape.fill(.black.opacity(0.82)))
        .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private func dragGesture(for card: DeckCard) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { dragChanged($0.translation.height) }
            .onEnded { dragEnded(card, translation: $0.translation.height, predictedEnd: $0.predictedEndTranslation.height) }
    }

    private func dragChanged(_ dy: CGFloat) {
        guard !isAnimating else { return }
        dragOffset = dy < 0 ? dy : dy * 0.25
    }

    private func dragEnded(_ card: DeckCard, translation: CGFloat, predictedEnd: CGFloat) {
        guard !isAnimating else { return }
        if translation < -110 || predictedEnd < -320 {
            swipeUp(card)
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { dragOffset = 0 }
        }
    }

    // MARK: - 하단 컨트롤

    @ViewBuilder
    private var controls: some View {
        if let deck, let top = deck.top {
            if top.isAd {
                // 스와이프가 안 될 때도 광고에 갇히지 않도록 눌러서 넘길 수 있게 한다.
                Button {
                    guard !isAnimating else { return }
                    swipeUp(top)
                } label: {
                    Label("Swipe up to continue", systemImage: "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("deck.adContinue")
            } else {
                VStack(spacing: 10) {
                    hint(for: top)
                    ClassChipBar(
                        classes: classes,
                        prediction: mode == .review ? top.prediction : nil,
                        sampleProgress: sampleProgress,
                        isDisabled: isAnimating,
                        onSelect: { select($0, card: top) },
                        onAdd: addClass,
                        marksTutorialTarget: mode == .labeling
                    )
                    .tutorialTarget(mode == .labeling ? .chips : nil)
                }
            }
        }
    }

    private var sampleProgress: (counts: [UUID: Int], required: Int)? {
        guard mode == .labeling else { return nil }
        let required = settings.minSamplesPerClass
        let ready = classes.count >= 2 && classes.allSatisfy { (counts[$0.id] ?? 0) >= required }
        return ready ? nil : (counts, required)
    }

    private func hint(for card: DeckCard) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.up")
            switch mode {
            case .labeling:
                Text("Swipe up to skip · Tap a class to sort")
            case .review:
                if let id = card.prediction?.classID, let photoClass = classes.first(where: { $0.id == id }) {
                    Text("Swipe up to accept “\(photoClass.name)” · Tap another class to fix")
                } else {
                    Text("Tap a class to sort")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    // MARK: - 빈 상태

    @ViewBuilder
    private var emptyState: some View {
        switch mode {
        case .labeling:
            if !library.canRead {
                // 거부를 다시 생각해 보라고 하지 않고, 왜 비어 있는지와 바꾸는 곳만 알린다. (가이드라인 5.1.1(iv))
                EmptyStateView(
                    symbol: "photo.badge.exclamationmark",
                    title: "No photo access",
                    message: "Photos can't be shown or sorted without access to your library. You can change this anytime in Settings.",
                    actionTitle: "Open Settings",
                    action: openSettings
                )
            } else if engine.pendingReviewCount > 0 {
                EmptyStateView(
                    symbol: "checkmark.circle",
                    title: "You've seen every photo",
                    message: "\(engine.pendingReviewCount) photos sorted by AI are waiting for review."
                )
            } else {
                EmptyStateView(
                    symbol: "checkmark.circle",
                    title: "You've seen every photo",
                    message: "New photos you take will show up here."
                )
            }
        case .review:
            ReviewEmptyState()
        }
    }

    // MARK: - 툴바

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { deck?.undo() }
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(deck?.canUndo != true || isAnimating)
            .accessibilityLabel("Undo")
        }
        if mode == .labeling {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showJump = true
                } label: {
                    Image(systemName: "calendar")
                }
                .disabled(isAnimating || library.assets.count == 0)
                .accessibilityLabel("Jump to date")
                .accessibilityIdentifier("deck.jump")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            // 지금까지 분류한 사진 수. 누르면 분류한 사진을 최근 순/클래스별로 보고 고칠 수 있다.
            let total = counts.values.reduce(0, +)
            if total > 0 {
                Button {
                    showSorted = true
                } label: {
                    HStack(spacing: 4) {
                        Text("\(total) sorted")
                            .contentTransition(.numericText())
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.monospacedDigit())
                }
                .accessibilityIdentifier("deck.sorted")
            }
        }
    }

    // MARK: - 동작

    private func select(_ photoClass: PhotoClass, card: DeckCard) {
        guard !isAnimating else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { stamp = .photoClass(photoClass) }
        flyAway(delay: 0.18) { deck?.label(photoClass.id) }
    }

    private func swipeUp(_ card: DeckCard) {
        switch card {
        case .ad, .promo:
            flyAway { deck?.dismissAd() }
        case .photo:
            if mode == .review, card.prediction != nil {
                flyAway { deck?.accept() }
            } else {
                flyAway { deck?.skip() }
            }
        }
    }

    private func flyAway(delay: Double = 0, perform action: @escaping () -> Void) {
        isAnimating = true
        Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            withAnimation(.easeIn(duration: 0.22)) { dragOffset = -(cardHeight + 200) }
            try? await Task.sleep(for: .seconds(0.22))
            var reset = Transaction()
            reset.disablesAnimations = true
            withTransaction(reset) {
                dragOffset = 0
                stamp = nil
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { action() }
            isAnimating = false
        }
    }

    private func addClass() {
        if !purchases.isPro, classes.count >= AppConfig.Free.maxClasses {
            showPaywall = true
        } else {
            showClassEditor = true
        }
    }

    private func refreshStats() {
        counts = engine.labeledCounts()
        if mode == .review { reviewStats = labels.recentReviewStats() }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - 상태 배너

/// 자동 분류가 켜지기 전: 클래스별 샘플 진행률
private struct ActivationBanner: View {
    let activation: ActivationStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Group {
                    if activation.progress.count < 2 {
                        Text("Create at least 2 classes")
                    } else {
                        Text("Sort \(activation.remaining) more photos to start AI auto-sorting")
                    }
                }
                .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(activation.fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.display(.subheadline))
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            GraduatedScale(value: activation.fraction)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
    }
}

/// 자동 분류 진행 상태 + 검수 대기 수 + 무료 플랜의 하루 한도
private struct EngineStatusBanner: View {
    var stats: LabelStore.ReviewStats?
    /// 무료 플랜에서 오늘 한도를 다 썼을 때 보상형 광고를 보고 더 분류하는 버튼을 보여 줄지. 검토 탭만 켠다.
    var offersRewarded = false
    /// 무료 플랜에서 오늘 한도를 다 쓰면 무제한 자동 분류(Pro)로 안내하는 버튼을 보여 준다.
    var onUpgrade: (() -> Void)?

    @Environment(ClassificationEngine.self) private var engine
    @Environment(AdManager.self) private var ads
    @State private var showsNoAd = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
                if engine.pendingReviewCount > 0 {
                    Text("\(engine.pendingReviewCount) to review")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.rule, lineWidth: 1))
                }
            }
            if let progress {
                GraduatedScale(value: progress)
            }
            if isFreeLimitReached, let onUpgrade {
                Rectangle().fill(Theme.rule).frame(height: 1)
                // 한 줄에 들어가면 나란히, 문구가 긴 언어에서는 버튼을 아래로 내려 잘리지 않게 한다.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        upgradeLabel
                        Spacer(minLength: 0)
                        upgradeButton(onUpgrade)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        upgradeLabel
                        upgradeButton(onUpgrade)
                    }
                }
                // 광고가 아직 준비되지 않았어도 버튼은 보여 준다. 누르면 광고를 불러온 뒤 보여 주고, 없으면 알려 준다.
                if offersRewarded, canWatchAd {
                    rewardedButton
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
        // 한도에 닿으면 어느 탭에서든 광고를 미리 불러 둔다. 버튼은 자동 탭에만 나온다.
        .task(id: canWatchAd) {
            if canWatchAd { ads.preloadRewarded() }
        }
        .alert("No ad is available right now. Try again in a moment.", isPresented: $showsNoAd) {
            Button("OK") {}
        } message: {
            // 설정 화면의 버전 줄을 7번 눌러 광고 상태를 켰을 때만 실패 이유를 보여 준다.
            if ads.showsErrorDetail, let detail = ads.lastRewardedError {
                Text(verbatim: detail)
            }
        }
    }

    /// 한도 때문에 멈췄을 때만 광고를 제안한다. 분류할 사진이 남아 있지 않아 멈췄다면 광고를 봐도 더 분류할 것이 없다.
    private var canWatchAd: Bool {
        isFreeLimitReached && engine.lastStopReason == .dailyLimitReached && ads.canOfferRewarded
    }

    /// 사용자가 눌렀을 때만 보상형 광고를 보여 준다. 끝까지 보면 오늘 한도가 늘고 AI가 바로 이어서 분류한다.
    private var rewardedButton: some View {
        Button {
            Task { await watchAd() }
        } label: {
            HStack(spacing: 8) {
                if ads.isShowingRewarded {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "play.rectangle")
                }
                Text("Watch an ad to sort \(AppConfig.Free.rewardedAutoSorts) more photos")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.ruleCompact)
        .disabled(ads.isShowingRewarded)
        .accessibilityIdentifier("status.rewarded")
    }

    private func watchAd() async {
        switch await ads.showRewarded() {
        case .rewarded: engine.grantRewardedAutoSorts()
        case .closedEarly: break
        case .unavailable: showsNoAd = true
        }
    }

    private var upgradeLabel: some View {
        Label("Unlimited auto-sorting", systemImage: "sparkles")
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func upgradeButton(_ action: @escaping () -> Void) -> some View {
        Button("Upgrade to Pro", action: action)
            .buttonStyle(.inkCompact)
            .fixedSize()
            .accessibilityIdentifier("status.upgrade")
    }

    private var progress: Double? { engine.statusProgress }

    private var title: String { engine.statusTitle }

    /// 무료 플랜이고 오늘 자동 분류 한도를 다 썼다.
    private var isFreeLimitReached: Bool {
        engine.autoSortsLeftToday == 0 && !engine.isRunning
    }

    private var subtitle: String? {
        if let left = engine.autoSortsLeftToday {
            let limit = engine.freeAutoSortLimit
            if left == 0, !engine.isRunning {
                return String(localized: "Free plan: today's \(limit) photos are sorted. The AI continues tomorrow.")
            }
            return String(localized: "Free plan: the AI sorts up to \(limit) photos a day.")
        }
        if let accuracy = stats?.accuracy, let reviewed = stats?.reviewed, reviewed >= 5 {
            let percent = accuracy.formatted(.percent.precision(.fractionLength(0)))
            return String(localized: "Recent accuracy: \(percent)")
        }
        return String(localized: "Gets more accurate the more you sort")
    }
}

/// '선택한 사진만 허용'(제한 접근)일 때 고른 사진만 보인다고 알리고, 고른 사진을 바꿀 수 있게 한다.
/// 전체 접근을 권하지 않는다. 사용자의 선택을 다시 생각해 보라는 문구는 심사에서 반려된다. (가이드라인 5.1.1(iv))
private struct LimitedAccessBanner: View {
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "photo.on.rectangle")
                .font(.title3)
            Text("Only the photos you selected are shown.")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Change Selected Photos") {
                if let controller = AdManager.topViewController() {
                    PHPhotoLibraryLimitedPicker.present(from: controller)
                }
            }
            .buttonStyle(.inkCompact)
            .fixedSize()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
        .accessibilityIdentifier("sort.limitedAccess")
    }
}

/// AdMob 광고가 없을 때 광고 자리에 대신 나오는 Pro 안내 카드. 위로 넘기거나 버튼으로 요금제 화면을 연다.
private struct PromoCardView: View {
    let onUpgrade: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 44, weight: .ultraLight))
                .padding(.bottom, 4)
            Text("Organize your photos with no ads and no limits")
                .font(.display(.title2))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("No ads · Unlimited classes · Unlimited auto-sorting")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Upgrade to Pro", action: onUpgrade)
                .buttonStyle(.inkCompact)
                .padding(.top, 8)
                .accessibilityIdentifier("promo.upgrade")
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
        .accessibilityIdentifier("deck.promo")
    }
}

/// 자동 탭에 확인할 사진이 없을 때 이유와 할 일을 보여 준다.
/// AI가 분류한 사진은 바로 클래스에 들어가고, 자동 탭에서 한 장씩 맞는지 확인한다.
private struct ReviewEmptyState: View {
    @Environment(ClassificationEngine.self) private var engine
    @Environment(EmbeddingModelStore.self) private var modelStore
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let activation = engine.activationStatus()
        if !activation.isReady {
            EmptyStateView(
                symbol: "square.stack.3d.up",
                title: "Not enough samples yet",
                message: "Sort \(settings.minSamplesPerClass) photos into each class in the Manual tab, and the AI will sort the rest for you."
            )
        } else if !modelStore.isReady {
            VStack(spacing: 16) {
                EmptyStateView(
                    symbol: "cpu",
                    title: "AI model needed",
                    message: "Auto-sorting starts as soon as the model is downloaded."
                )
                ModelDownloadCard()
            }
        } else {
            EmptyStateView(
                symbol: "checkmark.seal",
                title: "Nothing to review",
                message: "Photos the AI sorts go directly into their classes in the Gallery. Tap a photo there to change its class."
            )
        }
    }
}
