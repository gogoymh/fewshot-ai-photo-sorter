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
                        // 카드를 채우려고 확대한 배경이라 세로로 긴 사진이면 카드 위아래로 넘친다. clipped()는 그림만 자르므로
                        // 터치를 받지 않게 해서, 넘친 부분이 위쪽 상태 배너의 버튼을 가리지 않게 한다.
                        .allowsHitTesting(false)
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
            // 앱을 막 켰을 때는 첫 배치에서 카드 크기가 잠깐 아주 작게 잡힌다. 그 크기로 한 번만 요청하면
            // 작은 이미지를 늘려 보여 주게 되므로, 크기가 제대로 잡힐 때 다시 요청한다. (받아 둔 이미지는 그대로 둔다)
            .task(id: ImageRequest(assetID: asset.localIdentifier, side: requestSide(for: geometry.size))) {
                let side = requestSide(for: geometry.size)
                guard side > 0 else { return }
                let size = CGSize(width: side, height: side)
                for await next in library.images(for: asset, targetSize: size, contentMode: .aspectFit) {
                    image = next
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        // clipShape()도 그림만 자른다. 카드의 드래그와 탭은 보이는 카드 안에서만 받는다.
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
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

    private struct ImageRequest: Hashable {
        let assetID: String
        let side: CGFloat
    }

    /// 카드에 맞는 요청 크기(픽셀). 카드가 아직 제대로 배치되지 않았으면 0.
    /// 크기가 조금씩 흔들릴 때마다 다시 요청하지 않도록 256픽셀 단위로 올림한다.
    private func requestSide(for size: CGSize) -> CGFloat {
        let longest = max(size.width, size.height)
        guard longest >= 200 else { return 0 }
        return (longest * displayScale / 256).rounded(.up) * 256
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
