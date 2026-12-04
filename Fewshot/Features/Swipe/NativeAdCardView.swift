import GoogleMobileAds
import SwiftUI
import UIKit

/// 사진 카드 사이에 끼워 넣는 AdMob 네이티브 광고 카드
struct NativeAdCardView: View {
    let ad: NativeAd
    /// 맨 위 카드일 때만 SDK에 광고를 등록한다. (실제 등록은 카드가 제 크기로 멈춘 뒤, SizedNativeAdView)
    /// 뒤 카드는 축소·이동된 상태라, 이때 등록하면 에셋이 광고 뷰 밖에 있는 것으로 측정된다.
    var isActive: Bool
    /// 광고 SDK의 UIKit 뷰가 터치를 가져가서 SwiftUI 드래그가 오지 않는다. 세로 드래그를 UIKit에서 받아 넘긴다.
    var onDragChanged: (_ translation: CGFloat) -> Void = { _ in }
    var onDragEnded: (_ translation: CGFloat, _ predictedEnd: CGFloat) -> Void = { _, _ in }

    var body: some View {
        NativeAdContainer(ad: ad, isActive: isActive, onDragChanged: onDragChanged, onDragEnded: onDragEnded)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
    }
}

private struct NativeAdContainer: UIViewRepresentable {
    let ad: NativeAd
    let isActive: Bool
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> DragForwarder { DragForwarder() }

    func makeUIView(context: Context) -> SizedNativeAdView {
        let adView = SizedNativeAdView()
        adView.backgroundColor = .secondarySystemBackground

        let badge = PaddedLabel()
        badge.text = String(localized: "Ad", comment: "Badge shown on sponsored cards")
        badge.font = .display(ofSize: 11, weight: .semibold)
        badge.textColor = .systemBackground
        badge.backgroundColor = .label
        badge.layer.cornerRadius = 4
        badge.clipsToBounds = true

        let advertiser = UILabel()
        advertiser.font = .systemFont(ofSize: 13, weight: .medium)
        advertiser.textColor = .secondaryLabel

        let header = UIStackView(arrangedSubviews: [badge, advertiser, UIView()])
        header.spacing = 8
        header.alignment = .center

        let media = MediaView()
        media.contentMode = .scaleAspectFit
        media.backgroundColor = .black
        media.layer.cornerRadius = 16
        media.clipsToBounds = true

        let icon = UIImageView()
        icon.layer.cornerRadius = 10
        icon.clipsToBounds = true
        icon.contentMode = .scaleAspectFill
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true

        let headline = UILabel()
        headline.font = .display(ofSize: 17, weight: .semibold)
        headline.numberOfLines = 2

        let body = UILabel()
        body.font = .systemFont(ofSize: 14)
        body.textColor = .secondaryLabel
        body.numberOfLines = 3

        let titleStack = UIStackView(arrangedSubviews: [headline, body])
        titleStack.axis = .vertical
        titleStack.spacing = 4

        let titleRow = UIStackView(arrangedSubviews: [icon, titleStack])
        titleRow.spacing = 12
        titleRow.alignment = .top

        var config = UIButton.Configuration.filled()
        config.cornerStyle = .fixed
        config.background.cornerRadius = 12
        config.baseBackgroundColor = .label
        config.baseForegroundColor = .systemBackground
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        let cta = UIButton(configuration: config)
        // 탭은 SDK가 처리해야 하므로 버튼 자체 입력은 끈다.
        cta.isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [header, media, titleRow, cta])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        adView.addSubview(stack)

        // 모든 에셋이 광고 뷰 안에 있도록 스택을 네 변에 고정한다.
        // 배지·제목·버튼은 내용 높이에 딱 맞추고, 남거나 모자란 공간은 미디어가 맡는다.
        // (스택 뷰는 고유 크기가 없어 hugging이 듣지 않으므로 낮은 우선순위의 높이 0 제약으로 조인다.)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: adView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: adView.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: adView.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: adView.bottomAnchor, constant: -18),
            media.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),
            media.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
        for view in [header, titleRow, cta] as [UIView] {
            let hug = view.heightAnchor.constraint(equalToConstant: 0)
            hug.priority = .defaultLow + 10
            hug.isActive = true
        }
        media.setContentHuggingPriority(.defaultLow, for: .vertical)
        media.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        for view in [badge, headline, cta] as [UIView] {
            view.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        // 공간이 정말 모자라면 (미디어가 최소 크기가 된 뒤) 본문이 먼저 줄어든다.
        body.setContentCompressionResistancePriority(.defaultHigh - 250, for: .vertical)

        adView.headlineView = headline
        adView.bodyView = body
        adView.iconView = icon
        adView.mediaView = media
        adView.advertiserView = advertiser
        adView.callToActionView = cta

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(DragForwarder.handlePan(_:)))
        pan.delegate = context.coordinator
        adView.addGestureRecognizer(pan)
        return adView
    }

    func updateUIView(_ adView: SizedNativeAdView, context: Context) {
        context.coordinator.onChanged = onDragChanged
        context.coordinator.onEnded = onDragEnded

        if adView.displayedAd !== ad {
            adView.displayedAd = ad
            (adView.headlineView as? UILabel)?.text = ad.headline
            (adView.bodyView as? UILabel)?.text = ad.body
            adView.bodyView?.isHidden = ad.body == nil
            (adView.iconView as? UIImageView)?.image = ad.icon?.image
            adView.iconView?.isHidden = ad.icon == nil
            (adView.advertiserView as? UILabel)?.text = ad.advertiser
            adView.advertiserView?.isHidden = ad.advertiser?.isEmpty ?? true
            (adView.callToActionView as? UIButton)?.configuration?.title = ad.callToAction
            adView.callToActionView?.isHidden = ad.callToAction == nil
            adView.mediaView?.mediaContent = ad.mediaContent
        }
        if isActive {
            adView.register(ad)
        } else {
            adView.cancelPendingRegistration()
        }
    }
}

/// 광고 카드의 세로 드래그를 SwiftUI로 넘긴다.
/// SDK의 탭 인식기와 함께 동작해야 광고 클릭과 스와이프가 모두 된다.
final class DragForwarder: NSObject, UIGestureRecognizerDelegate {
    var onChanged: (CGFloat) -> Void = { _ in }
    var onEnded: (CGFloat, CGFloat) -> Void = { _, _ in }

    @objc func handlePan(_ pan: UIPanGestureRecognizer) {
        // 카드가 손가락을 따라 움직이므로 카드가 아닌 창 좌표로 잰다.
        let translation = pan.translation(in: nil).y
        switch pan.state {
        case .changed:
            onChanged(translation)
        case .ended:
            // UIScrollView 감속과 같은 방식으로 손을 뗀 뒤 도착할 위치를 예측한다.
            let rate = UIScrollView.DecelerationRate.normal.rawValue
            let projected = pan.velocity(in: nil).y / 1000 * rate / (1 - rate)
            onEnded(translation, translation + projected)
        case .cancelled, .failed:
            onEnded(0, 0)
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

/// 카드가 제 크기·제자리에 멈춘 뒤에만 SDK에 광고를 등록한다.
///
/// SDK는 등록 순간 광고 뷰의 화면상 크기와, 광고 뷰 좌표로 잰 에셋 위치를 비교한다.
/// 뒤 카드(94%)에서 앞으로 올라오는 애니메이션 도중에 등록하면 광고 뷰는 축소된 크기로, 에셋은 원래 크기로 재져
/// 검사기가 "Advertiser assets outside native ad view"로 판정한다. 그래서 화면 프레임마다 확인하다가
/// 화면상 크기가 bounds와 같아지고 위치가 멈추면 등록한다.
final class SizedNativeAdView: NativeAdView {
    /// 에셋 뷰에 채워 넣은 광고 (등록 여부와 별개)
    var displayedAd: NativeAd?
    private var pendingAd: NativeAd?
    private var settleLink: CADisplayLink?
    private var lastFrameInWindow: CGRect?
    private var waitStarted: CFTimeInterval = 0
    /// 끝내 멈추지 않으면 이 시간 뒤에는 등록한다. (노출이 빠지지 않게)
    private static let settleTimeout: CFTimeInterval = 1.5

    func register(_ ad: NativeAd) {
        guard nativeAd !== ad, pendingAd !== ad else { return }
        pendingAd = ad
        guard settleLink == nil else { return }
        lastFrameInWindow = nil
        waitStarted = CACurrentMediaTime()
        let link = CADisplayLink(target: WeakTicker(self), selector: #selector(WeakTicker.tick))
        link.add(to: .main, forMode: .common)
        settleLink = link
    }

    /// 앞 카드에서 내려오면 기다리던 등록을 취소한다.
    func cancelPendingRegistration() {
        pendingAd = nil
        settleLink?.invalidate()
        settleLink = nil
    }

    fileprivate func checkSettled() {
        guard let ad = pendingAd else { return cancelPendingRegistration() }
        guard window != nil, bounds.width > 0, bounds.height > 0 else {
            lastFrameInWindow = nil
            return
        }
        layoutIfNeeded()
        let frame = convert(bounds, to: nil)
        defer { lastFrameInWindow = frame }
        let unscaled = abs(frame.width - bounds.width) < 0.5 && abs(frame.height - bounds.height) < 0.5
        let still = lastFrameInWindow.map { abs($0.minX - frame.minX) < 0.5 && abs($0.minY - frame.minY) < 0.5 } ?? false
        let timedOut = CACurrentMediaTime() - waitStarted > Self.settleTimeout
        guard (unscaled && still) || timedOut else { return }
        cancelPendingRegistration()
        // 중첩된 스택 안의 에셋 뷰까지 자리를 잡은 뒤에 등록한다.
        for subview in subviews { subview.layoutIfNeeded() }
        nativeAd = ad
    }

    deinit {
        settleLink?.invalidate()
    }
}

/// CADisplayLink가 광고 뷰를 붙잡지 않도록 약하게 참조한다.
private final class WeakTicker: NSObject {
    weak var view: SizedNativeAdView?
    init(_ view: SizedNativeAdView) { self.view = view }

    @objc func tick(_ link: CADisplayLink) {
        guard let view else { return link.invalidate() }
        view.checkSettled()
    }
}

private final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 6, dy: 2))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 12, height: size.height + 4)
    }
}
