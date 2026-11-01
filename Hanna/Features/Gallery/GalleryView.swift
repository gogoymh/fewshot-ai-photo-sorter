import Photos
import SwiftData
import SwiftUI

/// 사진 갤러리: 전체 / 분류된 사진 / 클래스별 / 검수 대기 / 건너뜀
///
/// 분류 탭에서는 분류한 사진을 다시 보고 고치는 시트로도 띄운다. (`isSheet`)
struct GalleryView: View {
    enum Filter: Hashable {
        case all
        /// 직접 분류했거나 검수로 확정한 사진 (최근에 분류한 순)
        case sorted
        case photoClass(UUID)
        case pending
        case skipped
    }

    let isSheet: Bool

    init(initialFilter: Filter = .all, isSheet: Bool = false) {
        _filter = State(initialValue: initialFilter)
        self.isSheet = isSheet
    }

    struct Badge {
        let classID: UUID
        let isPrediction: Bool
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibrary.self) private var library
    @Environment(LabelStore.self) private var labels
    @Environment(ClassificationEngine.self) private var engine
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var filter: Filter
    @State private var filtered: [PHAsset] = []
    @State private var badges: [String: Badge] = [:]
    @State private var selected: PHAsset?
    /// 여러 장 선택: 건너뛴 사진 등을 한꺼번에 분류하거나 분류 탭으로 되돌린다.
    @State private var isSelecting = false
    @State private var selection: Set<String> = []
    @State private var confirmReturn = false
    /// 공유할 파일을 꺼내는 중이면 진행 상황
    @State private var shareProgress: ShareProgress?
    @State private var shareTask: Task<Void, Never>?
    @State private var shareFailed = false

    struct ShareProgress: Equatable {
        var done: Int
        let total: Int
    }

    /// 한 줄에 보이는 사진 수. 두 손가락으로 벌리면 줄고(크게) 오므리면 는다(작게).
    @AppStorage("galleryColumns") private var columnCount = 3
    /// 핀치 중 마지막으로 열 수를 바꾼 시점의 배율
    @State private var pinchAnchor: CGFloat = 1
    private static let columnRange = 1...7

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: columnCount)
    }

    /// 열 수에 맞춘 썸네일 요청 크기(pt). 크게 볼수록 선명한 이미지를 받는다.
    private var thumbnailSide: CGFloat {
        max(110, 420 / CGFloat(columnCount))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if engine.isRunning {
                    sortingProgress
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .transition(.opacity)
                }
                filterBar
                    .padding(.vertical, 8)
                    .tutorialTarget(isSheet ? nil : .galleryFilters)
                grid
                    .tutorialTarget(isSheet ? nil : .galleryGrid)
            }
            // 아래로 당기면 다시 읽고, 새로 찍은 사진이 있으면 자동 분류도 이어서 한다.
            .refreshable {
                reload()
                engine.start()
            }
            .animation(.easeInOut(duration: 0.25), value: engine.isRunning)
            .simultaneousGesture(pinchToZoom)
            .sensoryFeedback(.selection, trigger: columnCount)
            .navigationTitle(isSheet ? Text("Sorted photos") : Text("Gallery"))
            // 큰 제목은 맨 위에서 펼쳐질 때 그리드를 다시 배치하게 만들어 화면이 떨릴 수 있다. 다른 탭처럼 작은 제목을 쓴다.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                ToolbarItem(placement: isSheet ? .topBarLeading : .topBarTrailing) {
                    Button(isSelecting ? "Cancel" : "Select") {
                        withAnimation(.snappy) {
                            isSelecting.toggle()
                            selection.removeAll()
                        }
                    }
                    .accessibilityIdentifier("gallery.select")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting { selectionBar }
            }
            .onChange(of: filter) { selection.removeAll() }
            .confirmationDialog(
                Text("Return \(selection.count) photos to the Sort tab?"),
                isPresented: $confirmReturn,
                titleVisibility: .visible
            ) {
                Button("Return to Sort") { returnSelectionToSort() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Their sorting is removed and they show up in the Sort tab again.")
            }
            .alert("Couldn't prepare the photos for sharing.", isPresented: $shareFailed) {
                Button("OK", role: .cancel) {}
            }
            .overlay {
                if let shareProgress { shareProgressCard(shareProgress) }
            }
            .overlay {
                if !library.canRead {
                    EmptyStateView(
                        symbol: "photo.on.rectangle",
                        title: "No photo access",
                        message: "Photos can't be shown or sorted without access to your library. You can change this anytime in Settings.",
                        actionTitle: "Open Settings",
                        action: {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    )
                } else if filter != .all, filtered.isEmpty {
                    EmptyStateView(symbol: "tray", title: "No photos", message: emptyMessage)
                }
            }
            .sheet(item: $selected) { asset in
                AssetDetailView(asset: asset)
            }
        }
        .task(id: reloadKey) {
            // 자동 분류 중에는 몇 장마다 바뀌므로 잠깐 모았다가 다시 읽는다. (키가 바뀌면 앞의 작업은 취소된다)
            if engine.isRunning { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            reload()
        }
    }

    private var reloadKey: String {
        "\(library.changeToken)-\(engine.labelsVersion)-\(engine.predictionsVersion)-\(filter)"
    }

    /// 자동 분류가 도는 동안 갤러리 숫자가 바뀌는 이유를 보여 준다.
    private var sortingProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(verbatim: engine.statusTitle)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                Spacer(minLength: 0)
            }
            if let progress = engine.statusProgress {
                GraduatedScale(value: progress, height: 8)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
        .accessibilityElement(children: .combine)
    }

    // MARK: - 필터

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(.all, title: String(localized: "All", comment: "Gallery filter"), glyph: nil, count: library.assets.count)
                filterChip(.sorted, title: String(localized: "Sorted photos"), glyph: nil, count: sortedCount)
                ForEach(classes) { photoClass in
                    filterChip(.photoClass(photoClass.id), title: photoClass.name, glyph: photoClass.emoji, count: count(for: photoClass.id))
                }
                filterChip(.pending, title: String(localized: "To review", comment: "Gallery filter"), glyph: "sparkle", count: engine.pendingReviewCount)
                filterChip(.skipped, title: String(localized: "Skipped", comment: "Gallery filter"), glyph: nil, count: nil)
            }
            .padding(.horizontal, 16)
        }
    }

    /// - Parameter glyph: 클래스 아이콘 값 (SF Symbol 이름 또는 예전 이모지)
    private func filterChip(_ value: Filter, title: String, glyph: String?, count: Int?) -> some View {
        let isSelected = filter == value
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            withAnimation(.snappy) { filter = value }
        } label: {
            HStack(spacing: 6) {
                if let glyph { ClassGlyph(stored: glyph).font(.footnote.weight(.medium)) }
                Text(verbatim: title).fontWeight(.semibold)
                if let count {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .opacity(0.55)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
            .background(shape.fill(isSelected ? Theme.ink : Theme.surface))
            .overlay(shape.strokeBorder(Theme.rule, lineWidth: isSelected ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(filterIdentifier(value))
    }

    private func filterIdentifier(_ value: Filter) -> String {
        switch value {
        case .all: "filter.all"
        case .sorted: "filter.sorted"
        case .photoClass(let id): "filter.class.\(classes.firstIndex { $0.id == id } ?? -1)"
        case .pending: "filter.pending"
        case .skipped: "filter.skipped"
        }
    }

    private func count(for classID: UUID) -> Int {
        badges.values.filter { $0.classID == classID && !$0.isPrediction }.count
    }

    private var sortedCount: Int {
        badges.values.filter { !$0.isPrediction }.count
    }

    // MARK: - 그리드

    /// 사진 앱처럼 벌리면 크게(열 수 감소), 오므리면 작게(열 수 증가). 한 번 핀치하는 동안 여러 단계 바뀔 수 있다.
    private var pinchToZoom: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let ratio = value.magnification / pinchAnchor
                if ratio > 1.3 {
                    changeColumns(by: -1)
                    pinchAnchor = value.magnification
                } else if ratio < 0.77 {
                    changeColumns(by: 1)
                    pinchAnchor = value.magnification
                }
            }
            .onEnded { _ in pinchAnchor = 1 }
    }

    private func changeColumns(by delta: Int) {
        let next = min(max(columnCount + delta, Self.columnRange.lowerBound), Self.columnRange.upperBound)
        guard next != columnCount else { return }
        withAnimation(.snappy(duration: 0.3)) { columnCount = next }
    }

    @ViewBuilder
    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            if filter == .all {
                let assets = library.assets
                ForEach(0..<assets.count, id: \.self) { index in
                    cell(assets.object(at: index))
                }
            } else {
                ForEach(filtered, id: \.localIdentifier) { asset in
                    cell(asset)
                }
            }
        }
    }

    private func cell(_ asset: PHAsset) -> some View {
        let badge = badges[asset.localIdentifier]
        let photoClass = badge.flatMap { badge in classes.first { $0.id == badge.classID } }
        let isChosen = selection.contains(asset.localIdentifier)
        return Button {
            if isSelecting {
                if isChosen {
                    selection.remove(asset.localIdentifier)
                } else {
                    selection.insert(asset.localIdentifier)
                }
            } else {
                selected = asset
            }
        } label: {
            AssetThumbnail(asset: asset, photoClass: photoClass, isPrediction: badge?.isPrediction ?? false, side: thumbnailSide)
                .overlay {
                    if isSelecting, isChosen {
                        Color.black.opacity(0.28)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelecting {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, isChosen ? Color.black : Color.black.opacity(0.25))
                            .shadow(color: .black.opacity(0.4), radius: 2)
                            .padding(6)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("gallery.cell")
        .accessibilityAddTraits(isSelecting && isChosen ? .isSelected : [])
    }

    // MARK: - 여러 장 선택

    /// 선택한 사진을 한꺼번에 처리하는 아래쪽 막대
    private var selectionBar: some View {
        VStack(spacing: 10) {
            HStack {
                let total = filter == .all ? library.assets.count : filtered.count
                let allChosen = total > 0 && selection.count == total
                Button(allChosen ? "Deselect All" : "Select All") {
                    selection = allChosen ? [] : visibleAssetIDs()
                }
                .accessibilityIdentifier("gallery.selectAll")
                Spacer()
                Text("\(selection.count) selected")
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            .font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                Button(action: shareSelection) {
                    Image(systemName: "square.and.arrow.up")
                }
                .buttonStyle(.rule)
                .frame(width: 60)
                .accessibilityLabel(Text("Share"))
                .accessibilityIdentifier("gallery.share")
                Menu {
                    ForEach(classes) { photoClass in
                        Button {
                            sortSelection(into: photoClass)
                        } label: {
                            if let symbol = PhotoClass.symbolName(for: photoClass.emoji) {
                                Label(photoClass.name, systemImage: symbol)
                            } else {
                                Text(verbatim: "\(photoClass.emoji) \(photoClass.name)")
                            }
                        }
                    }
                } label: {
                    Label("Sort into", systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.ink)
                .accessibilityIdentifier("gallery.sortInto")
                Button {
                    confirmReturn = true
                } label: {
                    Label("Return to Sort", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.rule)
                .accessibilityIdentifier("gallery.returnToSort")
            }
            .disabled(selection.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    /// 지금 필터에 보이는 사진 전부의 ID
    private func visibleAssetIDs() -> Set<String> {
        guard filter == .all else { return Set(filtered.map(\.localIdentifier)) }
        var ids = Set<String>(minimumCapacity: library.assets.count)
        library.assets.enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    private func sortSelection(into photoClass: PhotoClass) {
        let assets = library.assets(ids: Array(selection))
        labels.setLabel(assets: Array(assets.values), classID: photoClass.id)
        finishSelecting()
    }

    private func returnSelectionToSort() {
        labels.clearLabels(assetIDs: Array(selection))
        finishSelecting()
    }

    // MARK: - 공유

    /// 고른 사진을 원본 파일로 꺼내 iOS 공유 시트(에어드롭, 메시지, SNS, 드라이브 등)로 넘긴다.
    private func shareSelection() {
        let assets = orderedSelection()
        guard !assets.isEmpty, shareTask == nil else { return }
        shareProgress = ShareProgress(done: 0, total: assets.count)
        shareTask = Task {
            defer {
                shareTask = nil
                shareProgress = nil
            }
            do {
                let urls = try await PhotoExporter.export(assets) { shareProgress?.done = $0 }
                presentShareSheet(urls)
            } catch is CancellationError {
                PhotoExporter.cleanUp()
            } catch {
                PhotoExporter.cleanUp()
                shareFailed = true
            }
        }
    }

    /// 고른 사진을 갤러리에 보이는 순서대로
    private func orderedSelection() -> [PHAsset] {
        let chosen = selection
        guard filter == .all else { return filtered.filter { chosen.contains($0.localIdentifier) } }
        var result: [PHAsset] = []
        library.assets.enumerateObjects { asset, _, _ in
            if chosen.contains(asset.localIdentifier) { result.append(asset) }
        }
        return result
    }

    private func presentShareSheet(_ urls: [URL]) {
        guard !urls.isEmpty, let controller = AdManager.topViewController() else {
            PhotoExporter.cleanUp()
            return
        }
        let sheet = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        // 공유가 끝나거나 취소되면 꺼낸 파일을 지운다.
        sheet.completionWithItemsHandler = { _, _, _, _ in PhotoExporter.cleanUp() }
        sheet.popoverPresentationController?.sourceView = controller.view
        controller.present(sheet, animated: true)
    }

    private func shareProgressCard(_ progress: ShareProgress) -> some View {
        VStack(spacing: 14) {
            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
            Text("Preparing photos… \(progress.done)/\(progress.total)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Button("Cancel") { shareTask?.cancel() }
                .buttonStyle(.ruleCompact)
        }
        .padding(20)
        .frame(maxWidth: 280)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(.regularMaterial))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gallery.shareProgress")
    }

    private func finishSelecting() {
        withAnimation(.snappy) {
            selection.removeAll()
            isSelecting = false
        }
    }

    private var emptyMessage: LocalizedStringKey {
        switch filter {
        case .all: ""
        case .sorted: "Photos you sort show up here, newest first. Tap one to change its class."
        case .photoClass: "Photos you sort into this class in the Sort tab collect here."
        case .pending: "Photos the AI has sorted show up here while they wait for review."
        case .skipped: "Photos you skip while sorting collect here."
        }
    }

    // MARK: - 데이터

    private func reload() {
        badges = labels.galleryBadges()
        let ids: [String]
        switch filter {
        case .all:
            filtered = []
            return
        case .sorted:
            ids = labels.labeledAssetIDs()
        case .photoClass(let classID):
            ids = labels.assetIDs(labeledAs: classID)
        case .pending:
            ids = labels.pendingReviewRecords(limit: 10_000).map(\.assetID)
        case .skipped:
            ids = labels.skippedAssetIDs()
        }
        let map = library.assets(ids: ids)
        filtered = ids.compactMap { map[$0] }
    }
}

extension PHAsset: @retroactive Identifiable {
    public var id: String { localIdentifier }
}
