import XCTest

/// 온보딩 → 직접 분류 → 자동 분류 → 검수 → 갤러리 → 설정/결제 화면을 실제로 거치며 스크린샷을 남긴다.
///
/// 언어와 상관없이 돌도록 접근성 식별자와 탭 순서로만 조작한다.
/// 환경 변수 (xcodebuild에서는 TEST_RUNNER_ 접두어를 붙여 넘긴다):
/// - HANNA_UI_LANG: 앱 언어 (기본 en)
/// - HANNA_UI_CLASSES: 온보딩에서 고를 추천 클래스 번호, 쉼표로 구분 (기본 "3,6,7" = 풍경, 스크린샷, 문서)
/// - HANNA_UI_LABEL=1: 분류 덱에서 카드 9장을 고른 클래스 순서대로 돌아가며 분류한다
///   (보관함에 최신 사진부터 이 순서로 사진을 넣어 둔 경우에만 의미가 있다. scripts/screenshots.sh 참고)
/// - HANNA_SCREENSHOT_DIR: 스크린샷 PNG를 저장할 폴더
/// - HANNA_UI_NO_ADS=1: 광고와 광고 동의 창을 띄우지 않는다 (스토어 스크린샷용, 개발 빌드에서만 동작)
final class WalkthroughUITests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private var app: XCUIApplication!
    private var shotIndex = 0
    private var consentHandled = false

    private var language: String { environment["HANNA_UI_LANG"] ?? "en" }
    private var classIndices: [Int] {
        (environment["HANNA_UI_CLASSES"] ?? "3,6,7").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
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
        if environment["HANNA_UI_NO_ADS"] == "1" {
            app.launchArguments.append("-disableAds")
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

        if environment["HANNA_UI_LABEL"] == "1" {
            // 클래스마다 기본값(5장)씩 분류해야 AI가 시작한다. 온보딩 문구도 이 값("사진 5장만")으로 찍힌다.
            for step in 0..<(5 * classIndices.count) {
                dismissInterruptions()
                let chip = app.buttons["chip.\(step % classIndices.count)"]
                XCTAssertTrue(chip.waitForExistence(timeout: 5))
                chip.tap()
                Thread.sleep(forTimeInterval: 0.7)
            }
            dismissInterruptions()
            screenshot("sort-after-labeling")
            // 광고 카드(12장마다)가 나올 때까지 몇 장 건너뛴다.
            for _ in 0..<4 {
                dismissInterruptions()
                swipeUpOnCard()
                Thread.sleep(forTimeInterval: 0.7)
            }
            screenshot("sort-after-skips")
        }
        dismissInterruptions()

        // 검수 탭
        tab(1)
        if environment["HANNA_UI_LABEL"] == "1" {
            // AI가 첫 묶음을 분류할 때까지 기다린다.
            _ = app.buttons["chip.0"].waitForExistence(timeout: 180)
            Thread.sleep(forTimeInterval: 2)
        } else {
            Thread.sleep(forTimeInterval: 1.5)
        }
        screenshot("review")
        if environment["HANNA_UI_LABEL"] == "1" {
            XCTAssertTrue(app.buttons["chip.0"].exists, "AI가 분류한 사진이 검수 덱에 나와야 한다")
        }
        if app.buttons["chip.0"].exists {
            for _ in 0..<2 {
                swipeUpOnCard()
                Thread.sleep(forTimeInterval: 0.8)
            }
            screenshot("review-after-accepting")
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
        if let directory = environment["HANNA_SCREENSHOT_DIR"] {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(fileName).png")
            try? image.pngRepresentation.write(to: url)
        }
    }
}
