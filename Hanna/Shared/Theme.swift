import SwiftUI
import UIKit

/// 흑백 '측정 기기' 디자인 토큰.
///
/// 색은 잉크(글자·선)와 종이(배경) 두 가지뿐이고, 회색은 잉크의 농도로만 만든다.
/// 라이트 모드는 흰 종이에 검은 잉크, 다크 모드는 그 반대다.
/// 제목과 수치는 SF Pro Expanded로, 측정값(진행률·신뢰도)은 모두 `GraduatedScale` 눈금자로 보여 준다.
enum Theme {
    /// 글자·선·채움
    /// `Color.primary`는 반투명 막대(`.bar`) 위에서 효과 색(vibrancy)으로 그려져 버튼 채움이 회색·반투명해진다.
    /// 그래서 불투명한 시스템 글자색을 쓴다.
    static let ink = Color(uiColor: .label)
    /// 배경
    static let paper = Color(uiColor: .systemBackground)
    /// 배경 위에 한 단계 올라온 면
    static let surface = Color(uiColor: .secondarySystemBackground)
    /// 보조 글자
    static let muted = Color.primary.opacity(0.55)
    /// 가는 구분선·테두리
    static let rule = Color.primary.opacity(0.14)
    /// 토글이 켜졌을 때. 다크 모드에서 흰색이면 흰 손잡이가 묻히므로 회색을 쓴다.
    static let toggleOn = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.5, alpha: 1) : .black })

    /// 버튼·칩
    static let controlRadius: CGFloat = 12
    /// 배너·카드형 면
    static let panelRadius: CGFloat = 16
    /// 사진 카드
    static let cardRadius: CGFloat = 24
}

extension Font {
    /// 제목·수치용 SF Pro Expanded
    static func display(_ style: Font.TextStyle, weight: Font.Weight = .semibold) -> Font {
        .system(style, weight: weight).width(.expanded)
    }
}

extension UIFont {
    /// UIKit 화면(내비게이션 바, 광고 카드)에서 쓰는 SF Pro Expanded
    static func display(ofSize size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        .systemFont(ofSize: size, weight: weight, width: .expanded)
    }
}

// MARK: - 버튼

/// 주요 동작: 잉크로 채운 버튼
struct InkButtonStyle: ButtonStyle {
    /// true면 내용 크기에 맞춘 작은 버튼
    var compact = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, compact ? 16 : 20)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 36 : 52)
            .background(
                RoundedRectangle(cornerRadius: compact ? 10 : Theme.controlRadius, style: .continuous)
                    .fill(Theme.ink)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.2)
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

/// 보조 동작: 가는 테두리 버튼
struct RuleButtonStyle: ButtonStyle {
    var compact = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .subheadline.weight(.semibold) : .body.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, compact ? 16 : 20)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 36 : 52)
            .background(
                RoundedRectangle(cornerRadius: compact ? 10 : Theme.controlRadius, style: .continuous)
                    .strokeBorder(Theme.rule, lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.3)
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
    }
}

extension ButtonStyle where Self == InkButtonStyle {
    static var ink: InkButtonStyle { InkButtonStyle() }
    static var inkCompact: InkButtonStyle { InkButtonStyle(compact: true) }
}

extension ButtonStyle where Self == RuleButtonStyle {
    static var rule: RuleButtonStyle { RuleButtonStyle() }
    static var ruleCompact: RuleButtonStyle { RuleButtonStyle(compact: true) }
}

// MARK: - 눈금자

/// 눈금자 모양의 측정값 표시. 학습 진행, 다운로드, AI 신뢰도를 모두 이 모양으로 보여 준다.
/// 값까지의 눈금은 잉크로, 나머지는 옅게 그린다.
struct GraduatedScale: View {
    /// 0...1
    var value: Double
    var ticks = 40
    /// 긴 눈금 간격
    var majorEvery = 10
    var height: CGFloat = 12

    var body: some View {
        let value = min(max(value, 0), 1)
        Canvas { context, size in
            let step = size.width / CGFloat(ticks)
            let reached = value * Double(ticks)
            for index in 0...ticks {
                let x = min(max(CGFloat(index) * step, 0.5), size.width - 0.5)
                let isMajor = index % majorEvery == 0 || index == ticks
                let length = isMajor ? size.height : size.height * 0.5
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: size.height))
                tick.addLine(to: CGPoint(x: x, y: size.height - length))
                let isActive = value > 0 && Double(index) <= reached + 0.0001
                context.stroke(tick, with: .color(isActive ? .primary : .primary.opacity(0.18)), lineWidth: isMajor ? 1.2 : 1)
            }
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(baseline, with: .color(.primary.opacity(0.18)), lineWidth: 1)
            if value > 0 {
                var filled = Path()
                filled.move(to: CGPoint(x: 0, y: size.height - 0.5))
                filled.addLine(to: CGPoint(x: size.width * value, y: size.height - 0.5))
                context.stroke(filled, with: .color(.primary), lineWidth: 1.5)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.25), value: value)
        .accessibilityElement()
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }
}

/// 몇 개 중 몇 개를 채웠는지 보여 주는 작은 눈금 (클래스별 샘플 수)
struct TickCounter: View {
    let count: Int
    let total: Int
    var width: CGFloat = 30

    var body: some View {
        Canvas { context, size in
            let total = max(total, 1)
            let step = size.width / CGFloat(total)
            let barWidth = max(1, min(2, step - 1.5))
            for index in 0..<total {
                let rect = CGRect(x: CGFloat(index) * step, y: 0, width: barWidth, height: size.height)
                context.fill(Path(rect), with: .color(index < count ? .primary : .primary.opacity(0.2)))
            }
        }
        .frame(width: width, height: 10)
    }
}

// MARK: - 클래스 아이콘

/// 클래스 아이콘. 새 클래스는 SF Symbol 이름을 저장하고, 예전 버전에서 만든 클래스는 이모지를 저장하고 있다.
/// 이모지는 같은 뜻의 심볼로 바꿔 보여 주고, 짝이 없으면 흑백으로 보여 준다.
struct ClassGlyph: View {
    let stored: String

    init(_ photoClass: PhotoClass) {
        stored = photoClass.emoji
    }

    init(stored: String) {
        self.stored = stored
    }

    var body: some View {
        if let name = PhotoClass.symbolName(for: stored) {
            Image(systemName: name)
        } else {
            Text(verbatim: stored).grayscale(1)
        }
    }
}

// MARK: - 임베딩 그림

/// 임베딩 공간에서 사진들이 클래스별로 모이는 모습. 온보딩과 Pro 화면의 대표 그림이며 앱 아이콘과 같은 배치다.
/// 테두리 원 = 클래스, 점 = 분류된 사진, 겹원 = 가장 가까운 클래스로 분류되는 새 사진.
struct EmbeddingFigure: View {
    private static let ring: CGFloat = 0.135
    private static let clusters: [(x: CGFloat, y: CGFloat, count: Int)] = [(0.30, 0.33, 9), (0.71, 0.47, 8), (0.37, 0.74, 10)]
    private static let probe = CGPoint(x: 0.60, y: 0.24)

    var body: some View {
        Canvas { context, size in
            var generator = SeededGenerator(seed: 5)
            let side = min(size.width, size.height)
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * side, y: origin.y + y * side) }
            func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }

            let ringRadius = Self.ring * side
            let dot = side * 0.0147
            for cluster in Self.clusters {
                let center = point(cluster.x, cluster.y)
                context.stroke(circle(center, ringRadius), with: .color(.primary.opacity(0.35)), lineWidth: 1)
                // 점끼리 겹치지 않게 고르게 흩뿌린다.
                var placed: [CGPoint] = []
                var tries = 0
                while placed.count < cluster.count, tries < 4000 {
                    tries += 1
                    let angle = CGFloat.random(in: 0..<(2 * .pi), using: &generator)
                    let distance = ringRadius * 0.7 * sqrt(CGFloat.random(in: 0...1, using: &generator))
                    let candidate = CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
                    if placed.allSatisfy({ hypot($0.x - candidate.x, $0.y - candidate.y) >= dot * 3 }) {
                        placed.append(candidate)
                    }
                }
                for spot in placed {
                    let radius = dot * [0.8, 1.0, 1.0, 1.2].randomElement(using: &generator)!
                    context.fill(circle(spot, radius), with: .color(.primary))
                }
            }

            // 새 사진에서 가장 가까운 클래스(오른쪽) 테두리까지 점선
            let probe = point(Self.probe.x, Self.probe.y)
            let target = point(Self.clusters[1].x, Self.clusters[1].y)
            let length = hypot(target.x - probe.x, target.y - probe.y)
            let edge = CGPoint(x: target.x - (target.x - probe.x) / length * ringRadius, y: target.y - (target.y - probe.y) / length * ringRadius)
            for step in 1..<6 {
                let t = CGFloat(step) / 6
                let spot = CGPoint(x: probe.x + (edge.x - probe.x) * t, y: probe.y + (edge.y - probe.y) * t)
                context.fill(circle(spot, dot * 0.33), with: .color(.primary.opacity(0.6)))
            }
            context.stroke(circle(probe, dot * 2.4), with: .color(.primary), lineWidth: 1.5)
            context.fill(circle(probe, dot * 0.8), with: .color(.primary))
        }
        .accessibilityHidden(true)
    }
}

/// 그림이 매번 같게 나오도록 고정 시드를 쓰는 난수
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

}
