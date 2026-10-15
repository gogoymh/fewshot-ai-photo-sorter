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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                filterBar
                    .padding(.vertical, 8)
                grid
            }
            .navigationTitle(isSheet ? Text("Sorted photos") : Text("Gallery"))
            // 큰 제목은 맨 위에서 펼쳐질 때 그리드를 다시 배치하게 만들어 화면이 떨릴 수 있다. 다른 탭처럼 작은 제목을 쓴다.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isSheet {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .overlay {
                if !library.canRead {
                    EmptyStateView(symbol: "photo.on.rectangle", title: "Photo access needed", message: "Please allow photo access in Settings.")
                } else if filter != .all, filtered.isEmpty {
                    EmptyStateView(symbol: "tray", title: "No photos", message: emptyMessage)
                }
            }
            .sheet(item: $selected) { asset in
                AssetDetailView(asset: asset)
            }
        }
        .task(id: reloadKey) { reload() }
    }

    private var reloadKey: String {
        "\(library.changeToken)-\(engine.labelsVersion)-\(engine.predictionsVersion)-\(filter)"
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
    }

    private func count(for classID: UUID) -> Int {
        badges.values.filter { $0.classID == classID && !$0.isPrediction }.count
    }

    private var sortedCount: Int {
        badges.values.filter { !$0.isPrediction }.count
    }

    // MARK: - 그리드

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
        return Button {
            selected = asset
        } label: {
            AssetThumbnail(asset: asset, photoClass: photoClass, isPrediction: badge?.isPrediction ?? false)
        }
        .buttonStyle(.plain)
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
