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
    private var photosSinceAd = 0
    /// 네이티브 광고 로드가 연달아 실패한 횟수. 실패하면 30초부터 두 배씩(최대 10분) 기다렸다가 다시 요청한다.
    private var failedNativeLoads = 0
    @ObservationIgnored private var nativeRetryAt: ContinuousClock.Instant?
    @ObservationIgnored private var nativeRetry: Task<Void, Never>?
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

    /// 사진 사이에 끼울 카드
    enum CardAd {
        case native(NativeAd)
        /// AdMob 광고가 없을 때 대신 보여 주는 Pro 안내 카드
        case promo
    }

    /// 스토어 스크린샷·UI 테스트에서 광고를 끈 개발 빌드인지. 이때는 Pro 안내 카드도 끼우지 않는다.
    private static let isDisabledForTesting: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-disableAds")
        #else
        false
        #endif
    }()

    /// 광고를 넣을 차례면 카드를 하나 꺼낸다. 로드된 AdMob 광고가 없으면 Pro 안내 카드를 대신 넣어,
    /// 광고가 내려오지 않을 때도 `AppConfig.Ads.cardInterval`장마다 카드가 나오게 한다.
    func takeCardAdIfDue() -> CardAd? {
        guard photosSinceAd >= AppConfig.Ads.cardInterval, !Self.isDisabledForTesting else { return nil }
        photosSinceAd = 0
        if let ad = takeAd() { return .native(ad) }
        // 다음 차례를 위해 다시 요청한다. 실패 직후라면 기다리는 시간이 지난 뒤에만 요청한다.
        preload()
        return .promo
    }

    // MARK: - 보상형 광고

    enum RewardedResult {
        /// 끝까지 봐서 보상을 받았다.
        case rewarded
        /// 보상을 받기 전에 닫았다.
        case closedEarly
        /// 광고를 불러오거나 띄우지 못했다. (네트워크, 광고 없음 등)
        case unavailable
    }

    /// 마지막으로 보상형 광고를 보여 주지 못한 이유. TestFlight·개발 빌드에서만 안내 창에 함께 보여 준다.
    private(set) var lastRewardedError: String?
    /// 광고 오류 내용과 광고 상태를 화면에 보여 줄지. 설정 화면의 버전 줄을 7번 누르면 켜진다.
    /// (TestFlight와 App Store 심사 빌드를 구분할 수 없어서 빌드 종류로 켜지 않는다)
    private(set) var showsErrorDetail = false

    func toggleErrorDetail() {
        showsErrorDetail.toggle()
    }
    /// 마지막으로 네이티브 광고를 불러오지 못한 이유
    private(set) var lastNativeError: String?

    /// 광고가 나오지 않을 때 기기에서 원인을 확인하는 상태 요약. TestFlight·개발 빌드의 설정 화면에만 보여 준다.
    var diagnostics: String {
        let tracking: String
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized: tracking = "allowed"
        case .denied: tracking = "denied"
        case .restricted: tracking = "restricted"
        case .notDetermined: tracking = "not asked"
        @unknown default: tracking = "unknown"
        }
        return [
            "SDK started: \(isStarted ? "yes" : "no")",
            "Consent allows ads: \(ConsentInformation.shared.canRequestAds ? "yes" : "no")",
            "Tracking: \(tracking)",
            "Native ads ready: \(loadedAdCount)",
            "Photos since last ad: \(photosSinceAd) / \(AppConfig.Ads.cardInterval)",
            "Failed loads in a row: \(failedNativeLoads)",
            "Last native ad error: \(lastNativeError ?? "none")",
            "Last rewarded ad error: \(lastRewardedError ?? "none")",
        ].joined(separator: "\n")
    }

    /// 보상형 광고를 불러오거나 보여 주는 중
    private(set) var isShowingRewarded = false
    @ObservationIgnored private var rewardedAd: RewardedAd? {
        didSet { isRewardedReady = rewardedAd != nil }
    }
    /// 보상형 광고를 바로 보여 줄 수 있다. 준비되지 않았어도 버튼은 보여 주고, 누르면 불러온 뒤 보여 준다.
    private(set) var isRewardedReady = false
    @ObservationIgnored private var failedRewardedLoads = 0
    @ObservationIgnored private var rewardedRetry: Task<Void, Never>?
    @ObservationIgnored private var rewardedLoad: Task<Void, Never>?
    @ObservationIgnored private var rewardedDismissal: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var rewardEarned = false
    @ObservationIgnored private var rewardedPresentFailed = false
    @ObservationIgnored private var rewardedDidPresent = false

    /// 보상형 광고를 제안할 수 있는지. 광고 동의가 없거나 광고를 끈 개발 빌드에서는 SDK가 시작되지 않아 버튼을 숨긴다.
    var canOfferRewarded: Bool { isStarted }

    /// 보상형 광고를 미리 불러 둔다. 무료 한도를 다 쓴 사용자가 버튼을 누르면 바로 보여 주기 위해서다.
    func preloadRewarded() {
        guard isStarted, rewardedAd == nil, rewardedLoad == nil else { return }
        let unitID = AppConfig.Ads.rewardedAdUnitID
        logger.info("보상형 광고 로드 시작 \(unitID)")
        rewardedLoad = Task {
            do {
                rewardedAd = try await RewardedAd.load(with: unitID, request: Request())
                logger.info("보상형 광고 로드 완료")
                failedRewardedLoads = 0
                rewardedLoad = nil
            } catch {
                lastRewardedError = error.localizedDescription
                failedRewardedLoads += 1
                rewardedLoad = nil
                // 네이티브 광고와 같은 간격(30초부터 최대 10분)으로 기다렸다가 다시 요청한다.
                let delay = Self.nativeRetryDelay(afterFailures: failedRewardedLoads)
                logger.error("보상형 광고 로드 실패, \(delay)초 뒤 다시 요청: \(error.localizedDescription, privacy: .public)")
                rewardedRetry?.cancel()
                rewardedRetry = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(delay))
                    guard !Task.isCancelled else { return }
                    self?.preloadRewarded()
                }
            }
        }
    }

    /// 보상형 광고를 보여 주고, 광고가 닫힐 때까지 기다린다.
    func showRewarded() async -> RewardedResult {
        guard isStarted, !isShowingRewarded else { return .unavailable }
        isShowingRewarded = true
        lastRewardedError = nil
        defer {
            isShowingRewarded = false
            preloadRewarded()
        }
        if rewardedAd == nil {
            preloadRewarded()
            // 광고 서버 응답이 늦으면 버튼이 계속 돌기만 하므로 15초까지만 기다린다.
            let deadline = ContinuousClock.now + .seconds(15)
            while rewardedAd == nil, rewardedLoad != nil, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        guard let ad = rewardedAd else {
            logger.error("보여 줄 보상형 광고가 없다")
            if lastRewardedError == nil { lastRewardedError = "The ad took too long to load." }
            return .unavailable
        }
        rewardedAd = nil
        // 띄울 화면은 SDK가 앱의 맨 위 화면을 찾아 고른다. (SwiftUI 앱에서 Google이 권하는 방식)
        do {
            try ad.canPresent(from: nil)
        } catch {
            logger.error("보상형 광고를 띄울 수 없다: \(error.localizedDescription)")
            lastRewardedError = error.localizedDescription
            return .unavailable
        }
        rewardEarned = false
        rewardedPresentFailed = false
        rewardedDidPresent = false
        ad.fullScreenContentDelegate = self
        logger.info("보상형 광고 표시")
        await withCheckedContinuation { continuation in
            rewardedDismissal = continuation
            ad.present(from: nil) { [weak self] in
                self?.rewardEarned = true
            }
            // SDK가 뜨지도, 실패를 알리지도 않으면 버튼이 로딩 상태로 멈춘다. 8초 안에 뜨지 않으면 실패로 끝낸다.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard let self, !self.rewardedDidPresent, self.rewardedDismissal != nil else { return }
                self.logger.error("보상형 광고가 8초 안에 뜨지 않았다")
                self.rewardedPresentFailed = true
                self.lastRewardedError = "The ad did not appear."
                self.finishRewarded()
            }
        }
        logger.info("보상형 광고 닫힘: 보상 \(self.rewardEarned), 표시 실패 \(self.rewardedPresentFailed)")
        // 광고를 띄우지 못했으면 사용자가 아무 반응 없이 버튼만 누른 셈이므로 다시 시도하라고 알린다.
        if rewardedPresentFailed { return .unavailable }
        return rewardEarned ? .rewarded : .closedEarly
    }

    private func finishRewarded() {
        rewardedDismissal?.resume()
        rewardedDismissal = nil
    }

    /// 광고 카드 하나를 꺼낸다. 꺼낸 뒤 다음 광고를 미리 로드한다.
    private func takeAd() -> NativeAd? {
        #if DEBUG
        // UI 테스트: AdMob 광고가 내려오지 않는 상황(출시 전 앱)을 흉내 내 Pro 안내 카드를 확인한다.
        if ProcessInfo.processInfo.arguments.contains("-noAdFill") { return nil }
        #endif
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
        rewardedRetry?.cancel()
        rewardedRetry = nil
        nativeRetry?.cancel()
        nativeRetry = nil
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
        if let nativeRetryAt, ContinuousClock.now < nativeRetryAt { return }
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
        failedNativeLoads = 0
        nativeRetryAt = nil
    }

    /// 로드가 실패해도 앱을 다시 열 때까지 광고가 끊기지 않게, 기다렸다가 다시 요청한다.
    /// (전에는 다시 요청하지 않아서 첫 요청이 실패하면 그 뒤로 광고 카드가 나오지 않았다)
    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: any Error) {
        failedNativeLoads += 1
        let delay = Self.nativeRetryDelay(afterFailures: failedNativeLoads)
        logger.error("광고 로드 실패 (\(self.failedNativeLoads)번째), \(delay)초 뒤 다시 요청: \(error.localizedDescription, privacy: .public)")
        lastNativeError = error.localizedDescription
        nativeRetryAt = .now + .seconds(delay)
        nativeRetry?.cancel()
        nativeRetry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.preload()
        }
    }

    /// 30초, 60초, 120초 … 최대 10분
    static func nativeRetryDelay(afterFailures failures: Int) -> Int {
        min(600, 30 << min(max(failures - 1, 0), 5))
    }

    func adLoaderDidFinishLoading(_ adLoader: AdLoader) {
        if queue.count < AppConfig.Ads.preloadCount, !queue.isEmpty {
            preload()
        }
    }
}

extension AdManager: FullScreenContentDelegate {
    func adWillPresentFullScreenContent(_ ad: any FullScreenPresentingAd) {
        rewardedDidPresent = true
    }

    func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        finishRewarded()
    }

    func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        logger.error("보상형 광고 표시 실패: \(error.localizedDescription)")
        rewardedPresentFailed = true
        lastRewardedError = error.localizedDescription
        finishRewarded()
    }
}
