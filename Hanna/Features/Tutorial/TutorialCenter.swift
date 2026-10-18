import Observation
import SwiftUI

/// 실제 화면 위에서 한 단계씩 짚어 주는 사용법 안내.
///
/// 각 화면은 `tutorialTarget(_:)`으로 자기 위치를 알려 주고, `MainTabView` 위의 `TutorialOverlay`가 그 자리만 밝게 비춘다.
/// 단계가 바뀌면 `MainTabView`가 해당 탭으로 넘어간다.
@Observable
final class TutorialCenter {
    /// 안내 내용을 바꾸면 올린다. 이미 본 사용자에게도 새 안내가 한 번 자동으로 뜬다.
    /// 1: 정적인 안내, 2: 손가락 동작이 들어간 안내
    static let version = 2

    enum Target: Hashable {
        case card, chips, firstChip, status, reviewDeck, cameraClasses, firstCameraTile
        case galleryFilters, galleryGrid, tutorialRow
        /// 화면 맨 위 내비게이션 줄. 툴바 버튼은 위치를 알릴 수 없어 줄 전체를 비춘다.
        case topBar
    }

    /// 단계마다 손가락으로 보여 주는 동작. 차례로 재생하고 계속 반복한다.
    enum Hint {
        /// 비춘 영역에서 위로 쓸어 올리기. 카드 윤곽이 손가락을 따라 올라간다.
        case swipeUp
        /// 누르기. 대상이 있으면 그 대상의 `point`를, 없으면 비춘 영역의 `point`를 누른다.
        case tap(Target? = nil, at: UnitPoint = .center)
        /// 두 손가락으로 벌렸다가 오므리기
        case pinch(Target? = nil)
        /// 비춘 영역 아래쪽 눈금이 차오르기 (학습 진행)
        case fill

        var duration: Double {
            switch self {
            case .swipeUp: 1.9
            case .tap: 1.2
            case .pinch: 2.6
            case .fill: 2.2
            }
        }
    }

    struct Step {
        let tab: MainTabView.Tab
        let target: Target?
        /// 함께 비출 대상 (비추는 영역은 모두를 합친 사각형)
        var also: [Target] = []
        let title: LocalizedStringResource
        var message: LocalizedStringResource
        var hints: [Hint] = []
    }

    static let steps: [Step] = [
        Step(
            tab: .labeling, target: .card,
            title: "One photo at a time",
            message: "Photos from your library show up here one by one. Swipe up to skip a photo.",
            hints: [.swipeUp]
        ),
        Step(
            tab: .labeling, target: .chips,
            title: "Tap a class to sort",
            message: "Tap the class that fits. Every photo you sort becomes a sample the AI learns from.",
            hints: [.tap(.firstChip)]
        ),
        Step(
            tab: .labeling, target: .status,
            title: "Watch the AI learn",
            message: "Once each class has enough samples, the AI starts sorting the rest of your photos on its own.",
            hints: [.fill]
        ),
        Step(
            tab: .labeling, target: .topBar,
            title: "Undo, jump, and fix",
            message: "Top left: undo the last photo or jump to a date. Top right: see the photos you've sorted and change their class.",
            // 되돌리기 → 날짜 이동 → 분류한 사진 (오른쪽→왼쪽 언어에서는 좌우를 뒤집는다)
            hints: [.tap(at: UnitPoint(x: 0.083, y: 0.5)), .tap(at: UnitPoint(x: 0.228, y: 0.5)), .tap(at: UnitPoint(x: 0.86, y: 0.5))]
        ),
        Step(
            tab: .review, target: .reviewDeck,
            title: "Review the AI's picks",
            message: "The AI's guess is highlighted. Swipe up if it's right, or tap another class to fix it. Reviewing makes it more accurate.",
            hints: [.swipeUp]
        ),
        Step(
            tab: .camera, target: .cameraClasses,
            title: "Shoot straight into a class",
            message: "Pick a class, then take photos with the camera. They're saved to your library already sorted.",
            hints: [.tap(.firstCameraTile)]
        ),
        Step(
            tab: .gallery, target: .galleryFilters, also: [.galleryGrid],
            title: "Browse by class",
            message: "Filter your photos by class here. Pinch the grid to show more or fewer photos in each row.",
            hints: [.tap(.galleryFilters, at: UnitPoint(x: 0.3, y: 0.5)), .pinch(.galleryGrid)]
        ),
        Step(
            tab: .settings, target: .tutorialRow,
            title: "See this again anytime",
            message: "Replay this guide from Settings, where you can also manage classes and the AI model.",
            hints: [.tap(at: UnitPoint(x: 0.3, y: 0.5))]
        ),
    ]

    /// 지금 보여 주는 단계. nil이면 안내 중이 아니다.
    private(set) var index: Int?
    /// 각 대상의 화면 좌표(전역)
    var frames: [Target: CGRect] = [:]

    /// 분류 탭 오른쪽 위 'N장 분류됨' 버튼은 분류한 사진이 있어야 보인다. (SwipeDeckView가 알려 준다)
    var hasSortedPhotos = false

    var isRunning: Bool { index != nil }

    var step: Step? {
        guard let index else { return nil }
        var step = Self.steps[index]
        // 아직 분류한 사진이 없으면 오른쪽 위 버튼이 없으므로 그 자리를 누르지 않고, 나중에 나타난다고 설명한다.
        if step.target == .topBar, !hasSortedPhotos {
            step.message = "Top left: undo the last photo or jump to a date. Once you've sorted photos, a button appears at the top right to see them and change their class."
            step.hints = Array(step.hints.prefix(2))
        }
        return step
    }
    var isLastStep: Bool { index == Self.steps.count - 1 }

    func start() {
        index = 0
    }

    func next() {
        guard let index else { return }
        self.index = index + 1 < Self.steps.count ? index + 1 : nil
    }

    func stop() {
        index = nil
    }
}

extension View {
    /// 튜토리얼이 이 뷰를 비출 수 있도록 화면 위치를 알린다. nil이면 아무것도 하지 않는다.
    func tutorialTarget(_ target: TutorialCenter.Target?) -> some View {
        modifier(TutorialTargetModifier(target: target))
    }
}

private struct TutorialTargetModifier: ViewModifier {
    let target: TutorialCenter.Target?

    @Environment(TutorialCenter.self) private var tutorial: TutorialCenter?

    func body(content: Content) -> some View {
        if let target, let tutorial {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { tutorial.frames[target] = $0 }
                // 탭을 오가면 위치가 그대로라 onGeometryChange가 다시 불리지 않는다.
                // 다시 나타날 때마다 위치를 알려야 설정에서 '가이드 다시 보기'를 눌러도 해당 영역을 비출 수 있다.
                .background {
                    GeometryReader { proxy in
                        Color.clear.onAppear { tutorial.frames[target] = proxy.frame(in: .global) }
                    }
                }
                .onDisappear { tutorial.frames[target] = nil }
        } else {
            content
        }
    }
}
