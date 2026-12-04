import Photos
import SwiftUI

/// PHAsset 이미지를 비동기로 그린다. 저화질 → 고화질 순으로 바뀐다.
struct AssetImageView: View {
    let asset: PHAsset
    var targetSize: CGSize
    var contentMode: ContentMode = .fill
    /// 불러오는 동안 회색 판을 보여 줄지. 전체 화면 보기에서는 빈 화면이 낫다.
    var showsPlaceholder = true

    @Environment(PhotoLibrary.self) private var library
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if showsPlaceholder {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: asset.localIdentifier) {
            image = nil
            let pixels = CGSize(width: targetSize.width * displayScale, height: targetSize.height * displayScale)
            let mode: PHImageContentMode = contentMode == .fill ? .aspectFill : .aspectFit
            for await next in library.images(for: asset, targetSize: pixels, contentMode: mode) {
                image = next
            }
        }
    }
}

/// 갤러리 그리드 셀
struct AssetThumbnail: View {
    let asset: PHAsset
    var photoClass: PhotoClass?
    var isPrediction = false
    /// 요청할 썸네일 크기(pt)
    var side: CGFloat = 140

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AssetImageView(asset: asset, targetSize: CGSize(width: side, height: side))
            }
            .clipped()
            // clipped()는 그림만 자른다. 칸 밖으로 넘친 사진이 위의 필터 칩이나 옆 칸의 터치를 가로채지 않게 한다.
            .contentShape(Rectangle())
            .overlay(alignment: .bottomLeading) {
                if asset.mediaType == .video {
                    Label(asset.duration.durationText, systemImage: "play.fill")
                        .font(.caption2.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                // 사진 위에 올라가므로 화면 모드와 상관없이 검은 판에 흰 아이콘. AI 예측은 점선 테두리로 구분한다.
                if let photoClass {
                    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                    ClassGlyph(photoClass)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(shape.fill(.black.opacity(isPrediction ? 0.35 : 0.75)))
                        .overlay {
                            if isPrediction {
                                shape.strokeBorder(.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            }
                        }
                        .padding(4)
                }
            }
    }
}

extension TimeInterval {
    var durationText: String {
        let total = Int(rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
