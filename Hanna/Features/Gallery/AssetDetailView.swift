import AVKit
import Photos
import SwiftData
import SwiftUI

/// 사진 한 장 보기 + 분류 바꾸기
struct AssetDetailView: View {
    let asset: PHAsset

    @Environment(\.dismiss) private var dismiss
    @Environment(PhotoLibrary.self) private var library
    @Environment(LabelStore.self) private var labels
    @Environment(ClassificationEngine.self) private var engine
    @Query(sort: \PhotoClass.sortOrder) private var classes: [PhotoClass]

    @State private var player: AVPlayer?
    @State private var status: Status = .unlabeled

    private enum Status: Equatable {
        case unlabeled
        case skipped
        case labeled(UUID, LabelSource?)
        case predicted(UUID, Double)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                media
                statusRow
                ClassChipBar(
                    classes: classes,
                    prediction: currentPrediction,
                    onSelect: assign
                )
                .padding(.horizontal, 16)
                if status != .unlabeled {
                    Button("Clear sorting", role: .destructive) {
                        labels.clearLabel(assetID: asset.localIdentifier)
                        loadStatus()
                    }
                    .font(.subheadline)
                }
            }
            .padding(.bottom, 16)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(asset.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: loadStatus)
            .task {
                if asset.mediaType == .video, let item = await library.playerItem(for: asset) {
                    player = AVPlayer(playerItem: item)
                }
            }
            .onDisappear { player?.pause() }
        }
    }

    @ViewBuilder
    private var media: some View {
        if let player {
            VideoPlayer(player: player)
                .frame(maxHeight: .infinity)
        } else {
            AssetImageView(asset: asset, targetSize: CGSize(width: 1200, height: 1200), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
