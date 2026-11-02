import Foundation
import Observation

/// UserDefaults에 저장되는 사용자 설정
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) }
    }

    /// 자동 분류를 시작하기 전에 클래스마다 필요한 샘플 수
    var minSamplesPerClass: Int {
        didSet { defaults.set(minSamplesPerClass, forKey: Keys.minSamples) }
    }

    var strictness: Strictness {
        didSet { defaults.set(strictness.rawValue, forKey: Keys.strictness) }
    }

    /// 사진 앱 앨범 동기화
    var albumSyncEnabled: Bool {
        didSet { defaults.set(albumSyncEnabled, forKey: Keys.albumSync) }
    }

    /// 광고 동의/추적 허용을 물어본 적이 있는지.
    /// 첫 실행에서는 튜토리얼이 끝난 뒤에 묻는다. (`MainTabView.finishTutorial`)
    var hasIntroducedAds: Bool {
        didSet { defaults.set(hasIntroducedAds, forKey: Keys.adsIntroduced) }
    }

    /// 끝까지 봤거나 건너뛴 튜토리얼의 버전. `TutorialCenter.version`보다 낮으면 자동으로 띄운다.
    /// (튜토리얼이 바뀌면 이미 본 사용자에게도 한 번 더 보여 준다)
    var seenTutorialVersion: Int {
        didSet { defaults.set(seenTutorialVersion, forKey: Keys.tutorialVersion) }
    }

    /// AI가 처음으로 사진을 자동 분류한 날 (그날 0시). 무료 플랜은 이날만 한도를 넉넉하게 준다.
    /// 플랜과 상관없이 기록해, Pro를 쓰다 무료로 돌아와도 첫날 한도를 다시 받지 않게 한다.
    var firstAutoSortDay: Date? {
        didSet { defaults.set(firstAutoSortDay, forKey: Keys.firstAutoSortDay) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        let storedMin = defaults.integer(forKey: Keys.minSamples)
        minSamplesPerClass = storedMin == 0 ? AppConfig.Classification.defaultMinSamplesPerClass : storedMin
        strictness = defaults.string(forKey: Keys.strictness).flatMap(Strictness.init(rawValue:)) ?? .normal
        albumSyncEnabled = defaults.object(forKey: Keys.albumSync) as? Bool ?? true
        hasIntroducedAds = defaults.bool(forKey: Keys.adsIntroduced)
        seenTutorialVersion = defaults.integer(forKey: Keys.tutorialVersion)
        firstAutoSortDay = defaults.object(forKey: Keys.firstAutoSortDay) as? Date
        // 예전 버전의 하루 자동 분류 사용량 기록은 더 이상 쓰지 않는다.
        defaults.removeObject(forKey: "autoClassifiedDay")
        defaults.removeObject(forKey: "autoClassifiedCount")
    }

    private enum Keys {
        static let onboarding = "hasCompletedOnboarding"
        static let minSamples = "minSamplesPerClass"
        static let strictness = "strictness"
        static let albumSync = "albumSyncEnabled"
        static let adsIntroduced = "hasIntroducedAds"
        static let tutorialVersion = "seenTutorialVersion"
        static let firstAutoSortDay = "firstAutoSortDay"
    }
}
