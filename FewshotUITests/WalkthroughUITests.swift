import XCTest

/// 온보딩 → 직접 분류 → 자동 분류 → 검수 → 갤러리 → 설정/결제 화면을 실제로 거치며 스크린샷을 남긴다.
///
/// 언어와 상관없이 돌도록 접근성 식별자와 탭 순서로만 조작한다.
/// 환경 변수 (xcodebuild에서는 TEST_RUNNER_ 접두어를 붙여 넘긴다):
/// - FEWSHOT_UI_LANG: 앱 언어 (기본 en)
/// - FEWSHOT_UI_CLASSES: 온보딩에서 고를 추천 클래스 번호, 쉼표로 구분 (기본 "3,6,7" = 풍경, 스크린샷, 문서)
/// - FEWSHOT_UI_LABEL=1: 분류 덱에서 카드 9장을 고른 클래스 순서대로 돌아가며 분류한다
///   (보관함에 최신 사진부터 이 순서로 사진을 넣어 둔 경우에만 의미가 있다. scripts/screenshots.sh 참고)
/// - FEWSHOT_SCREENSHOT_DIR: 스크린샷 PNG를 저장할 폴더
/// - FEWSHOT_UI_NO_ADS=1: 광고와 광고 동의 창을 띄우지 않는다 (스토어 스크린샷용, 개발 빌드에서만 동작)
/// - FEWSHOT_UI_REWARDED=1: 무료 한도를 5장으로 줄이고(개발 빌드의 -freeAutoSortLimit), 한도에 닿으면 보상형 테스트 광고를 끝까지 본 뒤
///   AI가 더 분류하는지 확인한다. FEWSHOT_UI_LABEL=1과 함께 쓰고, 광고가 나와야 하므로 FEWSHOT_UI_NO_ADS는 쓰지 않는다.
final class WalkthroughUITests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private var app: XCUIApplication!
    private var shotIndex = 0
    private var consentHandled = false

    private var language: String { environment["FEWSHOT_UI_LANG"] ?? "en" }
    /// FEWSHOT_UI_REWARDED 확인에서 쓸 무료 한도. 개발 빌드는 -freeAutoSortLimit로 줄인다.
    private var freeLimit: Int { Int(environment["FEWSHOT_UI_FREE_LIMIT"] ?? "") ?? 5 }
    private var classIndices: [Int] {
        (environment["FEWSHOT_UI_CLASSES"] ?? "3,6,7").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(\(language))",
            "-AppleLocale", language.replacingOccurrences(of: "-", with: "_"),
            // 튜토리얼 오버레이가 화면을 가리지 않게 본 것으로 둔다.
            "-seenTutorialVersion", "999",
        ]
        if environment["FEWSHOT_UI_NO_ADS"] == "1" {
            app.launchArguments.append("-disableAds")
        }
        if environment["FEWSHOT_UI_REWARDED"] == "1" {
            app.launchArguments += ["-freeAutoSortLimit", "\(freeLimit)"]
        }
        // AdMob 광고가 내려오지 않는 상황: 광고 자리에 Pro 안내 카드가 나오는지 본다.
        if environment["FEWSHOT_UI_NO_FILL"] == "1" {
            app.launchArguments.append("-noAdFill")
        }
    }

    func testWalkthrough() throws {
        app.launch()
        dismissSystemAlerts()

        let primary = app.buttons["onboarding.primary"]
        if primary.waitForExistence(timeout: 5) {
            screenshot("onboarding-intro")
            primary.tap()
            screenshot("onboarding-permission")
            primary.tap()
            dismissSystemAlerts(wait: 3)
            // 권한을 막 허용했다면 '다음' 버튼이 한 번 더 필요할 수 있다.
            let firstSuggestion = app.buttons["suggestion.\(classIndices[0])"]
            if !firstSuggestion.waitForExistence(timeout: 3), primary.exists {
                primary.tap()
            }

            XCTAssertTrue(firstSuggestion.waitForExistence(timeout: 5))
            for index in classIndices {
                app.buttons["suggestion.\(index)"].tap()
            }
            screenshot("onboarding-classes")
            primary.tap()
            screenshot("onboarding-model")
            primary.tap()
        }

        dismissSystemAlerts(wait: 4)
        XCTAssertTrue(app.buttons["chip.0"].waitForExistence(timeout: 15), "분류 덱이 보여야 한다")
        screenshot("sort")

        if environment["FEWSHOT_UI_LABEL"] == "1" {
            // 클래스마다 기본값(5장)씩 분류해야 AI가 시작한다. 온보딩 문구도 이 값("사진 5장만")으로 찍힌다.
            for step in 0..<(5 * classIndices.count) {
                dismissInterruptions()
                let chip = app.buttons["chip.\(step % classIndices.count)"]
                if !chip.waitForExistence(timeout: 3) {
                    // 광고를 켠 실행에서는 사진 12장마다 광고 카드가 나오고 그동안 칩이 숨는다. 위로 넘기고 다시 찾는다.
                    screenshot("sort-no-chips")
                    // 광고 카드 위에서 쓸면 광고가 눌린 것으로 처리될 수 있어, 카드 아래의 넘기기 버튼을 누른다.
                    let adContinue = app.buttons["deck.adContinue"]
                    if adContinue.exists { adContinue.tap() } else { swipeUpOnCard() }
                    Thread.sleep(forTimeInterval: 1)
                    dismissInterruptions()
                }
                XCTAssertTrue(chip.waitForExistence(timeout: 5))
                chip.tap()
                Thread.sleep(forTimeInterval: 0.7)
            }
            dismissInterruptions()
            screenshot("sort-after-labeling")
            // 광고 카드(12장마다)가 나올 때까지 몇 장 건너뛴다.
            for _ in 0..<4 {
                dismissInterruptions()
                let adContinue = app.buttons["deck.adContinue"]
                if adContinue.exists { adContinue.tap() } else { swipeUpOnCard() }
                Thread.sleep(forTimeInterval: 0.7)
            }
            screenshot("sort-after-skips")
            if environment["FEWSHOT_UI_REWARDED"] == "1" {
                checkRewardedAd()
            } else {
                // 무료 플랜: AI가 하루 한도(30장) 안에서 남은 사진을 바로 클래스로 확정한다.
                tab(4)
                XCTAssertTrue(waitForAutoSorted(moreThan: 10, timeout: 300), "AI가 10장보다 많이 자동 분류해야 한다")
                screenshot("settings-after-auto")
                tab(0)
                Thread.sleep(forTimeInterval: 1)
                screenshot("sort-after-auto")
            }
        }
        dismissInterruptions()

        // 자동 탭: AI가 분류한 사진은 바로 클래스로 들어가고, 여기서 한 장씩 맞는지 확인한다.
        tab(1)
        Thread.sleep(forTimeInterval: 1.5)
        screenshot("review")
        if environment["FEWSHOT_UI_LABEL"] == "1" {
            XCTAssertTrue(app.buttons["chip.0"].waitForExistence(timeout: 10), "자동 탭에 AI가 분류한 사진이 확인용으로 나와야 한다")
            let adContinue = app.buttons["deck.adContinue"]
            if adContinue.exists { adContinue.tap() } else { swipeUpOnCard() }
            Thread.sleep(forTimeInterval: 1)
            screenshot("review-after-accept")
        }

        tab(2)
        Thread.sleep(forTimeInterval: 1)
        screenshot("camera")

        tab(3)
        Thread.sleep(forTimeInterval: 1.5)
        screenshot("gallery")

        tab(4)
        Thread.sleep(forTimeInterval: 1)
        screenshot("settings")
        let upgrade = app.descendants(matching: .any)["settings.upgrade"]
        if upgrade.waitForExistence(timeout: 3) {
            upgrade.tap()
            Thread.sleep(forTimeInterval: 2)
            screenshot("paywall")
        }
    }

    /// 한도(5장)에 닿으면 자동 탭 배너에 보상형 광고 버튼이 나오고, 광고를 끝까지 보면 AI가 더 분류한다.
    /// 수동 탭에는 이 버튼이 나오지 않는다.
    private func checkRewardedAd() {
        let rewarded = app.buttons["status.rewarded"]
        tab(1)
        let deadline = Date().addingTimeInterval(300)
        while !rewarded.exists, Date() < deadline {
            dismissInterruptions()
            Thread.sleep(forTimeInterval: 2)
        }
        XCTAssertTrue(rewarded.exists, "한도에 닿으면 자동 탭에 보상형 광고 버튼이 나와야 한다")
        screenshot("review-limit-rewarded")
        tab(0)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(rewarded.exists, "수동 탭에는 보상형 광고 버튼이 없어야 한다")
        tab(1)
        XCTAssertTrue(rewarded.waitForExistence(timeout: 5))
        rewarded.tap()
        Thread.sleep(forTimeInterval: 2)
        screenshot("rewarded-tapped")

        // Google 테스트 보상형 광고: 광고가 뜬 뒤 끝까지 기다렸다가 닫기 버튼을 누른다. 광고가 닫히면 탭 막대가 다시 눌린다.
        let chips = app.tabBars.buttons.element(boundBy: 4)
        Thread.sleep(forTimeInterval: 6)
        screenshot("rewarded-ad")
        // 영상이 끝나 보상이 주어질 때까지 기다린다. 그 전에 닫으면 보상을 받지 못한다.
        Thread.sleep(forTimeInterval: 34)
        let adDeadline = Date().addingTimeInterval(90)
        while Date() < adDeadline, !chips.isHittable {
            // 보상이 주어지면 오른쪽 위에 'Reward granted ✕'가 나온다. 웹으로 그린 광고라 접근성 요소로 찾을 수 없어 ✕ 위치를 누른다.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.945, dy: 0.09)).tap()
            Thread.sleep(forTimeInterval: 4)
        }
        screenshot("after-rewarded-ad")
        tab(4)
        XCTAssertTrue(waitForAutoSorted(moreThan: freeLimit, timeout: 240), "광고를 본 뒤에는 AI가 한도보다 더 분류해야 한다")
        screenshot("settings-after-rewarded")
        tab(0)
        Thread.sleep(forTimeInterval: 1)
        screenshot("sort-after-rewarded")
    }

    /// 설정의 '오늘 자동 분류 N / 한도' 값이 기준보다 커질 때까지 기다린다. (통계는 설정 아래쪽에 있어 스크롤한다)
    private func waitForAutoSorted(moreThan minimum: Int, timeout: TimeInterval) -> Bool {
        let row = app.descendants(matching: .any)["settings.autoSortedToday"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !row.exists || !row.isHittable { app.swipeUp() }
            if row.exists {
                let text = "\(row.label) \(row.value as? String ?? "")"
                if let before = text.components(separatedBy: " / ").first,
                   let count = before.split(separator: " ").last.flatMap({ Int($0) }),
                   count > minimum {
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 3)
        }
        return false
    }

    /// 2026-10-30 심사 반려 대응 확인 (가이드라인 4, 5.1.1(iv), 2.1).
    /// 사진 권한을 거부해도 온보딩이 다시 허용을 권하지 않고 넘어가고, 튜토리얼을 건너뛰면 추적 허용(ATT) 창이 뜬다.
    /// iPad 시뮬레이터에서 돌리면 iPhone 호환 창(375×667pt)에서 온보딩 화면이 잘리지 않는지 스크린샷으로 볼 수 있다.
    /// 앱을 지우고 새로 설치한 상태에서 돌린다. (추적 허용 상태는 앱을 지워야 초기화된다)
    func testDeniedPhotoAccessThenTrackingPrompt() throws {
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_")]
        app.resetAuthorizationStatus(for: .photos)
        app.launch()

        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        screenshot("denied-onboarding-intro")
        primary.tap()
        screenshot("denied-onboarding-permission")
        primary.tap()

        // 사진 권한 창: 일부 허용 / 전체 접근 허용 / 허용 안 함
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let photoAlert = springboard.alerts.firstMatch
        XCTAssertTrue(photoAlert.waitForExistence(timeout: 5), "사진 권한 창이 떠야 한다")
        photoAlert.buttons.element(boundBy: photoAlert.buttons.count - 1).tap()

        let firstSuggestion = app.buttons["suggestion.0"]
        XCTAssertTrue(firstSuggestion.waitForExistence(timeout: 5), "거부해도 다음 단계(클래스 고르기)로 넘어가야 한다")
        firstSuggestion.tap()
        app.buttons["suggestion.1"].tap()
        screenshot("denied-onboarding-classes")
        primary.tap()
        screenshot("denied-onboarding-model")
        primary.tap()

        let skip = app.buttons["tutorial.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "튜토리얼이 떠야 한다")
        screenshot("denied-tutorial")
        XCTAssertFalse(springboard.alerts.firstMatch.exists, "튜토리얼 중에는 추적 허용 창이 뜨지 않아야 한다")
        skip.tap()

        // 광고 동의 메시지(UMP 웹뷰)가 먼저 뜨면 첫 버튼(계속)을 누른다. 뜨는지는 지역과 AdMob 메시지 설정에 따라 다르다.
        let consent = app.webViews.firstMatch
        if consent.waitForExistence(timeout: 8), consent.buttons.firstMatch.waitForExistence(timeout: 8) {
            screenshot("denied-ad-consent")
            consent.buttons.firstMatch.tap()
        }

        let trackingAlert = springboard.alerts.firstMatch
        XCTAssertTrue(trackingAlert.waitForExistence(timeout: 15), "튜토리얼이 끝나면 추적 허용 창이 떠야 한다")
        screenshot("denied-tracking-prompt")
        trackingAlert.buttons.element(boundBy: 0).tap()
        screenshot("denied-sort")
        tab(3)
        screenshot("denied-gallery")
    }

    /// 갤러리 사진 보기: 누른 사진에서 열리고, 좌우로 넘기고, 누르면 막대가 숨고, 아래로 쓸면 닫힌다.
    /// 사진 권한을 허용하고(`xcrun simctl privacy <기기> grant photos com.minhyeong.albumate`) 사진이 3장 이상 있을 때 돌린다.
    func testGalleryViewer() throws {
        app.launchArguments.append("-disableAds")
        app.launch()
        let primary = app.buttons["onboarding.primary"]
        if primary.waitForExistence(timeout: 5) {
            primary.tap()
            primary.tap()
            dismissSystemAlerts(wait: 2)
            XCTAssertTrue(app.buttons["suggestion.0"].waitForExistence(timeout: 5))
            app.buttons["suggestion.0"].tap()
            app.buttons["suggestion.1"].tap()
            primary.tap()
            primary.tap()
        }
        tab(3)

        let cells = app.buttons.matching(identifier: "gallery.cell")
        XCTAssertTrue(cells.element(boundBy: 2).waitForExistence(timeout: 5), "사진이 3장 이상 있어야 한다")
        cells.element(boundBy: 2).tap()
        let close = app.buttons["viewer.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 3), "사진 보기가 열려야 한다")
        screenshot("viewer-third")

        // 누른 사진(세 번째)에서 열리고, 오른쪽으로 넘기면 앞 사진, 첫 사진에서는 더 넘어가지 않는다.
        let pager = app.descendants(matching: .any)["viewer.pager"]
        func page() -> String { (pager.value as? String)?.components(separatedBy: " / ").first ?? "" }
        // 사람이 넘기듯 화면 가운데에서 가로로 쓸어 넘긴다.
        func swipe(_ direction: CGFloat) {
            let start = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.5 - direction * 0.25, dy: 0.5))
            let end = pager.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + direction * 0.25, dy: 0.5))
            start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(page(), "3", "누른 사진에서 열려야 한다")
        swipe(1)
        XCTAssertEqual(page(), "2", "오른쪽으로 넘기면 앞 사진이 나와야 한다")
        swipe(1)
        XCTAssertEqual(page(), "1")
        swipe(1)
        XCTAssertEqual(page(), "1", "첫 사진에서는 더 넘어가지 않아야 한다")
        swipe(-1)
        XCTAssertEqual(page(), "2", "왼쪽으로 넘기면 다음 사진이 나와야 한다")
        screenshot("viewer-second")

        // 보면서 바로 분류를 바꾼다.
        app.buttons["chip.0"].firstMatch.tap()
        screenshot("viewer-sorted")

        // 한 번 누르면 막대를 숨기고, 다시 누르면 보인다.
        pager.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 2), "누르면 막대가 숨어야 한다")
        screenshot("viewer-no-bars")
        pager.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 2))

        // 아래로 쓸면 닫힌다.
        pager.swipeDown(velocity: .fast)
        XCTAssertTrue(close.waitForNonExistence(timeout: 3), "아래로 쓸면 닫혀야 한다")
        screenshot("viewer-closed")

        // 한참 아래에 있는 사진도 그 자리에서 열린다. (전체 보관함은 수천 장일 수 있다)
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1)
        let farCell = cells.allElementsBoundByIndex.first { $0.isHittable && $0.frame.midY > 300 }
        XCTAssertNotNil(farCell)
        farCell?.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(Int(page()) ?? 0, 30, "아래쪽 사진을 누르면 그 사진에서 열려야 한다")
        screenshot("viewer-far")
    }

    /// 세로로 긴 사진(스크린샷)이 분류 카드에 떠 있어도 카드 위 배너의 버튼이 눌린다.
    /// 카드 배경을 채우려고 확대한 사진이 카드 위로 넘쳐서, 'Upgrade to Pro'와 광고 보기 버튼이 눌리지 않았다(1.0 (14)).
    /// 모델이 없는 새 설치에서 돌린다. 온보딩이 모델을 내려받기 시작하므로, 같은 배너 자리의 '다운로드 취소' 버튼으로 확인한다.
    /// 사진 권한을 허용하고 보관함 맨 앞(최신) 사진이 세로로 긴 스크린샷일 때 돌린다.
    func testStatusBannerAboveTallPhoto() throws {
        app.launchArguments.append("-disableAds")
        app.launch()
        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5), "모델이 없는 새 설치여야 한다")
        primary.tap()
        primary.tap()
        dismissSystemAlerts(wait: 2)
        XCTAssertTrue(app.buttons["suggestion.0"].waitForExistence(timeout: 5))
        app.buttons["suggestion.0"].tap()
        app.buttons["suggestion.1"].tap()
        primary.tap()
        primary.tap()
        dismissSystemAlerts(wait: 2)

        let cancel = app.buttons["Cancel download"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), "모델을 내려받는 중이어야 한다")
        XCTAssertTrue(app.descendants(matching: .any)["deck.top"].waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5)
        screenshot("tall-photo-banner")
        cancel.tap()
        XCTAssertTrue(app.buttons["Get"].waitForExistence(timeout: 3), "카드 위 배너의 버튼이 눌려야 한다")
        screenshot("tall-photo-banner-after-tap")
    }

    /// 무료 플랜: 사진을 12장 넘기면 광고 카드가 나오고, 설정의 광고 상태(버전 줄을 7번 누르면 보인다)에 로드 결과가 보인다.
    /// 광고를 켠 채(개발 빌드는 Google 테스트 광고) 사진이 13장 이상 있는 새 설치에서 돌린다.
    func testNativeAdCardAfterTwelvePhotos() throws {
        app.launch()
        let primary = app.buttons["onboarding.primary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5), "새 설치여야 한다")
        primary.tap()
        primary.tap()
        dismissSystemAlerts(wait: 2)
        XCTAssertTrue(app.buttons["suggestion.0"].waitForExistence(timeout: 5))
        app.buttons["suggestion.0"].tap()
        app.buttons["suggestion.1"].tap()
        primary.tap()
        primary.tap()
        dismissSystemAlerts(wait: 2)
        dismissInterruptions()

        let adContinue = app.buttons["deck.adContinue"]
        var passed = 0
        while passed < 16, !adContinue.exists {
            dismissInterruptions()
            swipeUpOnCard()
            passed += 1
            Thread.sleep(forTimeInterval: 0.8)
        }
        screenshot("native-ad-card")
        XCTAssertTrue(adContinue.waitForExistence(timeout: 3), "사진 12장을 넘기면 광고 카드가 나와야 한다")
        // 12장째를 넘기면 광고가 다음 카드로 들어가므로, 한 장 더 넘기면 맨 위에 온다.
        XCTAssertLessThanOrEqual(passed, 13, "광고 카드는 사진 12장마다 나와야 한다")

        // 광고 상태는 설정 화면의 버전 줄을 7번 눌러야 보인다.
        tab(4)
        let version = app.descendants(matching: .any)["settings.version"]
        for _ in 0..<8 where !version.isHittable { app.swipeUp() }
        version.tap(withNumberOfTaps: 7, numberOfTouches: 1)
        let diagnostics = app.staticTexts["settings.adDiagnostics"]
        for _ in 0..<3 where !diagnostics.exists { app.swipeDown() }
        XCTAssertTrue(diagnostics.waitForExistence(timeout: 3), "설정에 광고 상태가 보여야 한다")
        XCTAssertTrue(diagnostics.label.contains("SDK started: yes"), diagnostics.label)
        screenshot("settings-ad-diagnostics")
    }

    // MARK: - 도우미

    private func tab(_ index: Int) {
        let button = app.tabBars.buttons.element(boundBy: index)
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    private func swipeUpOnCard() {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// 광고 동의(UMP) 웹뷰 메시지가 떠 있으면 첫 버튼(계속)을 누르고, 이어지는 시스템 알림도 닫는다.
    private func dismissInterruptions() {
        // Release 빌드: AdMob 콘솔의 추적 안내 메시지('Continue')가 ATT 창보다 먼저 뜬다.
        let explainer = app.buttons.matching(NSPredicate(format: "label == 'Continue' AND identifier != 'onboarding.primary'")).firstMatch
        // 광고 카드의 버튼 이름도 'Continue'일 수 있으므로 안내 메시지는 한 번만 처리한다. (누르면 광고가 눌린다)
        if !consentHandled, explainer.exists, explainer.isHittable {
            explainer.tap()
            dismissSystemAlerts(wait: 4)
            // 안내 메시지를 닫은 뒤에 보이는 웹뷰는 광고의 것이다. 동의 메시지로 잘못 알고 누르면 광고가 눌린다.
            consentHandled = true
        }
        // 광고 카드 안에도 웹뷰가 있을 수 있으므로 동의 메시지는 한 번만 처리한다.
        let consent = app.webViews.firstMatch
        if !consentHandled, consent.waitForExistence(timeout: 1),
           consent.buttons.firstMatch.waitForExistence(timeout: 8) {
            consent.buttons.firstMatch.tap()
            consentHandled = true
            dismissSystemAlerts(wait: 4)
        } else {
            dismissSystemAlerts(wait: 0.5)
        }
    }

    /// 앱 위에 뜬 시스템 알림을 닫는다.
    /// 버튼이 3개인 사진 권한 알림은 '전체 접근 허용'(가운데), 나머지(추적, 위치)는 첫 버튼(허용 안 함)을 누른다.
    private func dismissSystemAlerts(wait: TimeInterval = 1) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var deadline = Date().addingTimeInterval(wait)
        while Date() < deadline {
            let alert = springboard.alerts.firstMatch
            if alert.exists, alert.buttons.count > 0 {
                let index = alert.buttons.count == 3 ? 1 : 0
                alert.buttons.element(boundBy: index).tap()
                deadline = Date().addingTimeInterval(1.5)
            } else {
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
    }

    private func screenshot(_ name: String) {
        // 화면 전환 애니메이션이 끝난 뒤 찍는다.
        Thread.sleep(forTimeInterval: 0.8)
        shotIndex += 1
        let fileName = "\(language)-\(String(format: "%02d", shotIndex))-\(name)"
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = environment["FEWSHOT_SCREENSHOT_DIR"] {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(fileName).png")
            try? image.pngRepresentation.write(to: url)
        }
    }
}
