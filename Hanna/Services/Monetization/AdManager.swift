import AppTrackingTransparency
import Foundation
import GoogleMobileAds
import Observation
import OSLog
import UIKit
import UserMessagingPlatform

/// Google AdMob 광고 관리: 사진 사이의 네이티브 광고, 무료 한도를 늘리는 보상형 광고.
///
/// 순서: UMP 동의(유럽 등) → ATT 권한 → SDK 시작 → 네이티브 광고 미리 로드.
/// 보상형 광고는 사용자가 버튼을 눌렀을 때만 보여 준다. (분류 중에 저절로 뜨는 광고는 AdMob 정책 위반)
/// Pro 사용자는 아무것도 하지 않는다.
@Observable
final class AdManager: NSObject {
    private(set) var isStarted = false
    private(set) var loadedAdCount = 0
    private(set) var privacyOptionsRequired = false

    @ObservationIgnored private var queue: [NativeAd] = []
    @ObservationIgnored private var loader: AdLoader?
    @ObservationIgnored private var isStarting = false
    /// 분류·검토 탭에서 넘긴 사진 수를 합쳐 센다. 두 탭을 오가도 `AppConfig.Ads.cardInterval`장마다 광고가 나온다.
    @ObservationIgnored private var photosSinceAd = 0
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.bundleID, category: "Ads")

    var hasAd: Bool { loadedAdCount > 0 }

    func startIfNeeded(isPro: Bool) async {
        guard !isPro, !isStarted, !isStarting else { return }
        #if DEBUG
        // 스토어 스크린샷·UI 테스트: 광고 카드와 동의 창이 화면을 가리지 않게 한다. (개발 빌드에서만)
        if ProcessInfo.processInfo.arguments.contains("-disableAds") { return }
        #endif
        isStarting = true
        defer { isStarting = false }

        await gatherConsent()

        // 추적 허용은 광고 동의 결과와 상관없이 한 번 묻는다. 광고 SDK를 시작하기(데이터를 모으기) 전이어야 한다.
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            await Self.waitUntilActive()
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }

        guard ConsentInformation.shared.canRequestAds else {
            logger.info("광고 동의가 없어 광고를 요청하지 않아요.")
            return
        }

        _ = await MobileAds.shared.start()
        isStarted = true
        preload()
    }

    /// 사진 카드 한 장을 넘겼을 때 (분류·검토 탭 공통)
    func notePhotoPassed() {
        photosSinceAd += 1
    }

    /// 광고를 넣을 차례면 하나 꺼낸다. 아직 로드된 광고가 없으면 다음 장에서 다시 시도한다.
    func takeAdIfDue() -> NativeAd? {
        guard photosSinceAd >= AppConfig.Ads.cardInterval, let ad = takeAd() else { return nil }
        photosSinceAd = 0
        return ad
    }

    // MARK: - 보상형 광고

    enum RewardedResult {
        /// 끝까지 봐서 보상을 받았다.
        case rewarded
        /// 보상을 받기 전에 닫았다.
        case closedEarly
        /// 보여 줄 광고를 불러오지 못했다. (네트워크, 광고 없음 등)
        case unavailable
    }

    /// 보상형 광고를 불러오거나 보여 주는 중
    private(set) var isShowingRewarded = false
    @ObservationIgnored private var rewardedAd: RewardedAd?
    @ObservationIgnored private var rewardedLoad: Task<Void, Never>?
    @ObservationIgnored private var rewardedDismissal: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var rewardEarned = false

    /// 보상형 광고를 제안할 수 있는지. 광고 동의가 없거나 광고를 끈 개발 빌드에서는 SDK가 시작되지 않아 버튼을 숨긴다.
    var canOfferRewarded: Bool { isStarted }

    /// 보상형 광고를 미리 불러 둔다. 무료 한도를 다 쓴 사용자가 버튼을 누르면 바로 보여 주기 위해서다.
    func preloadRewarded() {
        guard isStarted, rewardedAd == nil, rewardedLoad == nil else { return }
        rewardedLoad = Task {
            do {
                rewardedAd = try await RewardedAd.load(with: AppConfig.Ads.rewardedAdUnitID, request: Request())
            } catch {
                logger.error("보상형 광고 로드 실패: \(error.localizedDescription)")
            }
            rewardedLoad = nil
        }
    }

    /// 보상형 광고를 보여 주고, 광고가 닫힐 때까지 기다린다.
    func showRewarded() async -> RewardedResult {
        guard isStarted, !isShowingRewarded else { return .unavailable }
        isShowingRewarded = true
        defer {
            isShowingRewarded = false
            preloadRewarded()
        }
        if rewardedAd == nil {
            preloadRewarded()
            await rewardedLoad?.value
        }
        guard let ad = rewardedAd, let root = Self.topViewController() else { return .unavailable }
        rewardedAd = nil
        rewardEarned = false
        ad.fullScreenContentDelegate = self
        await withCheckedContinuation { continuation in
            rewardedDismissal = continuation
            ad.present(from: root) { [weak self] in
                self?.rewardEarned = true
            }
        }
        return rewardEarned ? .rewarded : .closedEarly
    }

    private func finishRewarded() {
        rewardedDismissal?.resume()
        rewardedDismissal = nil
    }

    /// 광고 카드 하나를 꺼낸다. 꺼낸 뒤 다음 광고를 미리 로드한다.
    private func takeAd() -> NativeAd? {
        guard !queue.isEmpty else { return nil }
        let ad = queue.removeFirst()
        loadedAdCount = queue.count
        preload()
        return ad
    }

    func presentPrivacyOptions() async {
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: Self.topViewController())
        } catch {
            logger.error("개인정보 옵션 표시 실패: \(error.localizedDescription)")
        }
    }

    /// Pro가 되면 들고 있던 광고를 버린다.
    func discardAll() {
        queue.removeAll()
        loadedAdCount = 0
        rewardedAd = nil
    }

    private func gatherConsent() async {
        let parameters = RequestParameters()
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
            try await ConsentForm.loadAndPresentIfRequired(from: Self.topViewController())
        } catch {
            logger.error("광고 동의 처리 실패: \(error.localizedDescription)")
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    private func preload() {
        guard isStarted, queue.count < AppConfig.Ads.preloadCount, loader?.isLoading != true else { return }
        let mediaOptions = NativeAdMediaAdLoaderOptions()
        mediaOptions.mediaAspectRatio = .any
        let loader = AdLoader(
            adUnitID: AppConfig.Ads.nativeAdUnitID,
            rootViewController: Self.topViewController(),
            adTypes: [.native],
            options: [mediaOptions]
        )
        loader.delegate = self
        loader.load(Request())
        self.loader = loader
    }

    /// 앱이 활성 상태가 아닐 때 ATT를 요청하면 창이 뜨지 않고 그대로 끝난다. (실행 직후, 다른 시스템 창이 닫히는 중 등)
    private static func waitUntilActive() async {
        while UIApplication.shared.applicationState != .active, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

extension AdManager: NativeAdLoaderDelegate {
    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) {
        queue.append(nativeAd)
        loadedAdCount = queue.count
    }

    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: any Error) {
        logger.error("광고 로드 실패: \(error.localizedDescription)")
    }

    func adLoaderDidFinishLoading(_ adLoader: AdLoader) {
        if queue.count < AppConfig.Ads.preloadCount, !queue.isEmpty {
            preload()
        }
    }
}

extension AdManager: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        finishRewarded()
    }

    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        logger.error("보상형 광고 표시 실패: \(error.localizedDescription)")
        finishRewarded()
    }
}
