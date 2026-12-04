import SwiftUI

/// AI 모델 다운로드 안내/진행 카드
struct ModelDownloadCard: View {
    var compact = false

    @Environment(EmbeddingModelStore.self) private var modelStore
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3.weight(.light))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                if case .downloading(let progress) = modelStore.state {
                    GraduatedScale(value: progress)
                        .padding(.vertical, 2)
                    Text("\(progress.formatted(.percent.precision(.fractionLength(0)))) · Keeps downloading if you close the app")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                } else if !compact || modelStore.state != .ready {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            actionButton
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.surface))
        .alert("Download the AI model?", isPresented: $confirm) {
            Button("Download") { modelStore.startDownload() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is a one-time download of about \(Self.sizeText). Wi‑Fi is recommended. Your photos never leave your device.")
        }
    }

    static var sizeText: String {
        ByteCountFormatter.string(fromByteCount: AppConfig.Model.expectedBytes, countStyle: .file)
    }

    private var icon: String {
        switch modelStore.state {
        case .ready: "checkmark.seal.fill"
        case .downloading: "arrow.down.circle"
        case .failed: "exclamationmark.triangle"
        case .notDownloaded: "cpu"
        }
    }

    private var title: String {
        switch modelStore.state {
        case .ready: String(localized: "AI model ready")
        case .downloading: String(localized: "Downloading AI model")
        case .failed: String(localized: "Download failed")
        case .notDownloaded: String(localized: "Download AI model")
        }
    }

    private var detail: String {
        switch modelStore.state {
        case .ready: String(localized: "\(AppConfig.Model.displayName) · Runs on your device")
        case .downloading: ""
        case .failed(let message): message
        case .notDownloaded: String(localized: "Needed for auto-sorting (\(Self.sizeText)). Download it while you sort.")
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch modelStore.state {
        case .notDownloaded:
            Button("Get") { confirm = true }
                .buttonStyle(.inkCompact)
        case .failed:
            Button("Retry") { modelStore.startDownload() }
                .buttonStyle(.ruleCompact)
        case .downloading:
            Button {
                modelStore.cancelDownload()
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel download")
        case .ready:
            EmptyView()
        }
    }
}
