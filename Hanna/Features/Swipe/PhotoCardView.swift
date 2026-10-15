import AVKit
import Photos
import SwiftUI

/// 덱의 사진/동영상 카드. 흐린 배경 위에 원본 비율 그대로 보여 준다.
struct PhotoCardView: View {
    let asset: PHAsset
    var isTop: Bool

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var isLoadingVideo = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .blur(radius: 28)
                        .opacity(0.55)
                        .clipped()
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else {
                    ProgressView().tint(.white)
                }

                if let player {
                    VideoPlayer(player: player)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .onAppear { player.play() }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .overlay(alignment: .bottomLeading) { infoBar }
            .overlay {
                if asset.mediaType == .video, player == nil {
                    Button(action: playVideo) {
                        Image(systemName: isLoadingVideo ? "hourglass" : "play.fill")
                            .font(.title)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Circle().fill(.black.opacity(0.45)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play video")
                }
            }
            .task(id: asset.localIdentifier) {
                let longest = max(geometry.size.width, geometry.size.height) * displayScale
                let size = CGSize(width: longest, height: longest)
                for await next in library.images(for: asset, targetSize: size, contentMode: .aspectFit) {
                    image = next
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(isTop ? 0.25 : 0.1), radius: isTop ? 18 : 8, y: 8)
        .onChange(of: isTop) { _, top in
            if !top { stopVideo() }
        }
        .onDisappear(perform: stopVideo)
    }

    private var infoBar: some View {
        HStack(spacing: 8) {
            if asset.mediaType == .video {
                Label(asset.duration.durationText, systemImage: "video.fill")
            }
            if let date = asset.creationDate {
                Text(date, format: .dateTime.year().month().day())
            }
        }
        .font(.footnote.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.55)))
        .padding(14)
    }

    private func playVideo() {
        guard !isLoadingVideo else { return }
        isLoadingVideo = true
        Task {
            if let item = await library.playerItem(for: asset) {
                player = AVPlayer(playerItem: item)
            }
            isLoadingVideo = false
        }
    }

    private func stopVideo() {
        player?.pause()
        player = nil
    }
}
