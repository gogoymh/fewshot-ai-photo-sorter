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
    /// 첫 실행에서는 사진을 몇 장 분류해 본 뒤에 묻는다.
    var hasIntroducedAds: Bool {
        didSet { defaults.set(hasIntroducedAds, forKey: Keys.adsIntroduced) }
    }

    /// 무료 사용자의 오늘 자동 분류 사용량
    private(set) var autoClassifiedToday: Int

    @ObservationIgnored private var autoClassifiedDay: String

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        let storedMin = defaults.integer(forKey: Keys.minSamples)
        minSamplesPerClass = storedMin == 0 ? AppConfig.Classification.defaultMinSamplesPerClass : storedMin
        strictness = defaults.string(forKey: Keys.strictness).flatMap(Strictness.init(rawValue:)) ?? .normal
        albumSyncEnabled = defaults.object(forKey: Keys.albumSync) as? Bool ?? true
        hasIntroducedAds = defaults.bool(forKey: Keys.adsIntroduced)
        autoClassifiedDay = defaults.string(forKey: Keys.usageDay) ?? ""
        autoClassifiedToday = defaults.integer(forKey: Keys.usageCount)
        rollOverUsageIfNeeded()
    }

    func recordAutoClassified(_ count: Int) {
        rollOverUsageIfNeeded()
        autoClassifiedToday += count
        defaults.set(autoClassifiedToday, forKey: Keys.usageCount)
    }

    func remainingFreeAutoClassifications() -> Int {
        rollOverUsageIfNeeded()
        return max(0, AppConfig.Free.dailyAutoClassifyLimit - autoClassifiedToday)
    }

    private func rollOverUsageIfNeeded() {
        let today = Self.dayKey(.now)
        guard autoClassifiedDay != today else { return }
        autoClassifiedDay = today
        autoClassifiedToday = 0
        defaults.set(today, forKey: Keys.usageDay)
        defaults.set(0, forKey: Keys.usageCount)
    }

    private static func dayKey(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(components.year ?? 0)-\(components.month ?? 0)-\(components.day ?? 0)"
    }

    private enum Keys {
        static let onboarding = "hasCompletedOnboarding"
        static let minSamples = "minSamplesPerClass"
        static let strictness = "strictness"
        static let albumSync = "albumSyncEnabled"
        static let adsIntroduced = "hasIntroducedAds"
        static let usageDay = "autoClassifiedDay"
        static let usageCount = "autoClassifiedCount"
    }
}
