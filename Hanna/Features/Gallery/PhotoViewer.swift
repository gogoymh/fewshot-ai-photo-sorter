import AVKit
import Photos
import SwiftData
import SwiftUI

/// 갤러리에서 사진을 누르면 열리는 전체 화면 보기.
///
/// 사진 앱처럼 좌우로 넘겨 앞뒤 사진을 보고, 아래로 쓸어 닫는다.
/// iOS 18 이상에서는 누른 칸에서 커지고 그 칸으로 줄어들며 닫힌다. (iOS 17은 닫기 버튼으로만 닫는다)
/// 사진을 한 번 누르면 위아래 막대를 숨긴다. 아래 클래스 칩으로 보면서 분류를 바꾼다.
struct PhotoViewer: View {
    /// 넘겨 볼 사진들. 연 순간의 목록을 그대로 쓴다.
    /// 보는 중에 분류를 바꿔도 클래스별 목록에서 사진이 빠지며 자리가 밀리지 않게 한다.
    enum Assets {
        /// '전체' 필터: 보관함 전체 (수만 장일 수 있어 배열로 옮기지 않는다)
        case library(PHFetchResult<PHAsset>)
        case list([PHAsset])

        var count: Int {
            switch self {
            case .library(let result): result.count
            case .list(let assets): assets.count
            }
        }

        subscript(index: Int) -> PHAsset {
            switch self {
            case .library(let result): result.object(at: index)
            case .list(let assets): assets[index]
            }
        }
    }

    let assets: Assets
    /// 보고 있는 사진이 바뀔 때마다. 갤러리가 그 칸으로 스크롤해 두어, 닫으면 그 칸으로 돌아간다.
    let onPageChange: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var position: Int?
    @State private var showsBars = true
    /// 아래로 쓸어 닫는 중 손가락이 움직인 거리
    @State private var dismissOffset: CGSize = .zero
    @State private var isDismissDragging = false

    init(assets: Assets, startIndex: Int, onPageChange: @escaping (Int) -> Void = { _ in }) {
        self.assets = assets
        self.onPageChange = onPageChange
        _position = State(initialValue: startIndex)
    }

    private var current: PHAsset? {
        guard let position, assets.count > 0 else { return nil }
        return assets[min(max(position, 0), assets.count - 1)]
    }

    /// 아래로 끌어내린 정도 (0~1). 사진이 작아지고 뒤의 갤러리가 비쳐 보인다.
    private var dismissProgress: CGFloat {
        min(max(dismissOffset.height / 320, 0), 1)
    }

    private var barsVisible: Bool { showsBars && !isDismissDragging }

    var body: some View {
        ZStack {
            (showsBars ? Theme.paper : Color.black)
                .opacity(1 - dismissProgress)
                .ignoresSafeArea()
            pager
                .scaleEffect(1 - dismissProgress * 0.3)
                .offset(x: dismissOffset.width, y: max(dismissOffset.height, 0))
        }
        .overlay(alignment: .top) {
            if barsVisible, let current {
                topBar(current)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            if barsVisible, let current {
                PhotoClassPanel(asset: current)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .statusBarHidden(!showsBars)
        .animation(.easeInOut(duration: 0.2), value: barsVisible)
        .presentationBackground(.clear)
        // 확대 전환이 기본으로 주는 쓸어 닫기는 끈다. 첫 장, 마지막 장에서 가로로 넘기는 손짓까지 닫기로 받아들이기 때문이다.
        // 아래로 쓸어 닫기는 `downwardDismissGesture`가 맡는다.
        .interactiveDismissDisabled()
        .onChange(of: position) { _, newValue in
            if let newValue { onPageChange(newValue) }
        }
    }

    // MARK: - 넘기기

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<assets.count, id: \.self) { index in
                    PhotoPage(asset: assets[index], isCurrent: index == position)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .contentShape(Rectangle())
                        .onTapGesture { showsBars.toggle() }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        // 사진 앱처럼 첫 장, 마지막 장에서 더 넘기면 튕긴다. (사진이 한 장뿐이어도)
        .scrollBounceBehavior(.always, axes: .horizontal)
        .scrollPosition(id: $position)
        .scrollIndicators(.hidden)
        .scrollDisabled(isDismissDragging)
        .downwardDismissGesture(
            onChange: { translation in
                isDismissDragging = true
                dismissOffset = translation
            },
            onEnd: { translation, velocity in
                if translation.height > 120 || velocity.height > 900 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        dismissOffset = .zero
                        isDismissDragging = false
                    }
                }
            }
        )
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("viewer.pager")
        // VoiceOver와 UI 테스트에 몇 번째 사진인지 알린다.
        .accessibilityValue(Text(verbatim: "\((position ?? 0) + 1) / \(assets.count)"))
    }

    // MARK: - 위 막대

    private func topBar(_ asset: PHAsset) -> some View {
        HStack(spacing: 0) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier("viewer.close")
            Spacer(minLength: 8)
            if let date = asset.creationDate {
                VStack(spacing: 1) {
                    Text(date, format: .dateTime.year().month().day())
                        .font(.subheadline.weight(.semibold))
                    Text(date, format: .dateTime.hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("viewer.date")
            }
            Spacer(minLength: 8)
            // 날짜를 가운데에 두기 위해 닫기 버튼만큼 비운다.
            Color.clear.frame(width: 44, height: 44)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.bar, ignoresSafeAreaEdges: .top)
    }
}

/// 사진 한 장. 동영상은 보고 있는 장에서만 플레이어를 만들고, 넘기면 멈추고 놓는다.
private struct PhotoPage: View {
    let asset: PHAsset
    let isCurrent: Bool

    @Environment(PhotoLibrary.self) private var library
    @State private var player: AVPlayer?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                AssetImageView(asset: asset, targetSize: proxy.size, contentMode: .fit, showsPlaceholder: false)
                if let player {
                    VideoPlayer(player: player)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .task(id: isCurrent) {
            guard asset.mediaType == .video else { return }
            if isCurrent {
                if player == nil, let item = await library.playerItem(for: asset) {
                    player = AVPlayer(playerItem: item)
                }
            } else {
                player?.pause()
                player = nil
            }
        }
        .onDisappear { player?.pause() }
    }
}

/// 보고 있는 사진의 분류 상태와 클래스 칩
private struct PhotoClassPanel: View {
    let asset: PHAsset

    @Environment(LabelStore.self) private var labels
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var status: Status = .unlabeled
    /// 칩을 눌러 분류할 때마다 올린다 (햅틱)
    @State private var assignCount = 0

    private enum Status: Equatable {
        case unlabeled
        case skipped
        case labeled(UUID, LabelSource?)
        case predicted(UUID, Double)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                statusRow
                Spacer(minLength: 0)
                if status != .unlabeled {
                    Button("Clear sorting", role: .destructive) {
                        labels.clearLabel(assetID: asset.localIdentifier)
                        loadStatus()
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            ClassChipBar(
                classes: classes,
                prediction: currentPrediction,
                onSelect: assign,
                playsPredictionFeedback: false
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .sensoryFeedback(.selection, trigger: assignCount)
        .onChange(of: asset.localIdentifier, initial: true) { loadStatus() }
    }

    private var currentPrediction: DeckPrediction? {
        switch status {
        case .labeled(let id, _): DeckPrediction(classID: id, confidence: 1)
        case .predicted(let id, let confidence): DeckPrediction(classID: id, confidence: confidence)
        default: nil
        }
    }

    private var statusRow: some View {
        HStack(spacing: 6) {
            switch status {
            case .unlabeled:
                Image(systemName: "questionmark.circle")
                Text("Not sorted yet")
            case .skipped:
                Image(systemName: "forward.fill")
                Text("Skipped")
            case .labeled(let id, let source):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.ink)
                Text(verbatim: "\(className(id)) · \(sourceText(source))")
            case .predicted(let id, let confidence):
                Image(systemName: "sparkle").foregroundStyle(Theme.ink)
                Text("AI suggestion: \(className(id)) \(confidence.formatted(.percent.precision(.fractionLength(0)))) · Waiting for review")
            }
        }
        .font(.subheadline)
        .lineLimit(2)
        .monospacedDigit()
        .foregroundStyle(Theme.muted)
    }

    private func className(_ id: UUID) -> String {
        guard let photoClass = classes.first(where: { $0.id == id }) else { return String(localized: "Deleted class") }
        return photoClass.name
    }

    private func sourceText(_ source: LabelSource?) -> String {
        switch source {
        case .manual, nil: String(localized: "Sorted by you")
        case .reviewAccepted: String(localized: "AI suggestion accepted")
        case .reviewCorrected: String(localized: "AI suggestion corrected")
        case .auto: String(localized: "Sorted automatically by AI")
        }
    }

    private func assign(_ photoClass: PhotoClass) {
        let source: LabelSource
        switch status {
        case .predicted(let id, _): source = id == photoClass.id ? .reviewAccepted : .reviewCorrected
        default: source = .manual
        }
        labels.setLabel(asset: asset, classID: photoClass.id, source: source)
        assignCount += 1
        loadStatus()
    }

    private func loadStatus() {
        guard let record = labels.record(for: asset.localIdentifier) else {
            status = .unlabeled
            return
        }
        if let id = record.labelClassID {
            status = .labeled(id, record.labelSource)
        } else if record.isSkipped {
            status = .skipped
        } else if let id = record.predictedClassID {
            status = .predicted(id, record.predictionConfidence)
        } else {
            status = .unlabeled
        }
    }
}

// MARK: - 아래로 쓸어 닫기 (iOS 18 이상)

/// 아래쪽으로 뚜렷하게 끌 때만 시작하는 팬 제스처. 가로 손짓은 시작하지 않아 사진 넘기기(스크롤)가 그대로 받는다.
@available(iOS 18.0, *)
private struct DownwardDismissGesture: UIGestureRecognizerRepresentable {
    let onChange: (CGSize) -> Void
    let onEnd: (_ translation: CGSize, _ velocity: CGSize) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view)
        let size = CGSize(width: translation.x, height: translation.y)
        switch recognizer.state {
        case .began, .changed:
            onChange(size)
        case .ended, .cancelled:
            let velocity = recognizer.velocity(in: recognizer.view)
            onEnd(size, CGSize(width: velocity.x, height: velocity.y))
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.y > 0 && velocity.y > abs(velocity.x) * 1.5
        }

        /// 스크롤과 함께 인식되고, 시작하면 `scrollDisabled`로 스크롤을 멈춘다.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

extension View {
    @ViewBuilder
    fileprivate func downwardDismissGesture(
        onChange: @escaping (CGSize) -> Void,
        onEnd: @escaping (_ translation: CGSize, _ velocity: CGSize) -> Void
    ) -> some View {
        if #available(iOS 18.0, *) {
            gesture(DownwardDismissGesture(onChange: onChange, onEnd: onEnd))
        } else {
            self
        }
    }
}

// MARK: - 확대 전환 (iOS 18 이상)

extension View {
    /// 갤러리 칸: 사진 보기가 이 칸에서 커지고, 닫으면 이 칸으로 줄어든다.
    @ViewBuilder
    func photoZoomSource(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// 사진 보기: 갤러리 칸에서 커지고, 아래로 쓸면 그 칸으로 줄어들며 닫힌다.
    @ViewBuilder
    func photoZoomTransition(sourceID: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}
