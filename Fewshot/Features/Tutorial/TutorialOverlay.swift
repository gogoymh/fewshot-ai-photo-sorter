import SwiftUI

/// 튜토리얼 단계마다 화면을 어둡게 덮고, 설명할 부분만 뚫어 비춘 뒤 그 옆에 설명 카드를 띄운다.
struct TutorialOverlay: View {
    /// 끝까지 봤거나 건너뛰었을 때
    let onFinish: () -> Void

    @Environment(TutorialCenter.self) private var tutorial

    private let calloutGap: CGFloat = 14
    /// 설명 카드가 대상 위아래에 들어갈 수 있는지 판단할 때 쓰는 대략적인 높이
    private let calloutEstimate: CGFloat = 172

    var body: some View {
        // 바깥은 안전 영역을 지켜 상태 막대·홈 표시줄 높이를 읽고, 안쪽은 화면 전체를 덮는다.
        GeometryReader { safe in
            let insets = safe.safeAreaInsets
            GeometryReader { proxy in
                content(proxy: proxy, insets: insets)
            }
            .ignoresSafeArea()
        }
    }

    private func content(proxy: GeometryProxy, insets: EdgeInsets) -> some View {
        let origin = proxy.frame(in: .global).origin
        let hole = spotlight(in: proxy, origin: origin, insets: insets)
        let layout = CalloutLayout(hole: hole, size: proxy.size, insets: insets, gap: calloutGap, estimate: calloutEstimate)
        return ZStack(alignment: .topLeading) {
            dimming(size: proxy.size, hole: hole)
            if let hole {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.9), lineWidth: 1)
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
                    .allowsHitTesting(false)
            }
            if let step = tutorial.step, let hole, !step.hints.isEmpty {
                GestureHintLayer(
                    hints: step.hints,
                    hole: hole,
                    region: layout.overlapsHole ? hole.divided(atDistance: max(90, hole.height - layout.reservedInHole), from: .minYEdge).slice : hole,
                    frameOf: { localFrame(of: $0, in: proxy, origin: origin) }
                )
                .id(tutorial.index)
            }
            if let step = tutorial.step {
                callout(step)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: layout.alignment)
                    .padding(.horizontal, 16)
                    .padding(.top, layout.top)
                    .padding(.bottom, layout.bottom)
            }
        }
        .animation(.snappy(duration: 0.3), value: hole)
    }

    // MARK: - 비출 자리

    private func spotlight(in proxy: GeometryProxy, origin: CGPoint, insets: EdgeInsets) -> CGRect? {
        guard let step = tutorial.step, let target = step.target else { return nil }
        if target == .topBar {
            return CGRect(x: 8, y: insets.top + 2, width: proxy.size.width - 16, height: 50)
        }
        let frames = ([target] + step.also).compactMap { localFrame(of: $0, in: proxy, origin: origin) }
        guard let first = frames.first else { return nil }
        return frames.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -6, dy: -6)
            .intersection(CGRect(origin: .zero, size: proxy.size))
    }

    /// 대상의 위치를 이 오버레이 좌표로. 화면 밖으로 나간 부분은 잘라 낸다.
    private func localFrame(of target: TutorialCenter.Target, in proxy: GeometryProxy, origin: CGPoint) -> CGRect? {
        guard let frame = tutorial.frames[target], frame.width > 1, frame.height > 1 else { return nil }
        let visible = frame.offsetBy(dx: -origin.x, dy: -origin.y).intersection(CGRect(origin: .zero, size: proxy.size))
        return visible.isNull || visible.height < 8 ? nil : visible
    }

    private func dimming(size: CGSize, hole: CGRect?) -> some View {
        Path { path in
            path.addRect(CGRect(origin: .zero, size: size))
            if let hole {
                path.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16), style: .continuous)
            }
        }
        .fill(Color.black.opacity(0.66), style: FillStyle(eoFill: true))
        // 안내 중에는 뒤 화면을 만지지 못하게 한다.
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    // MARK: - 설명 카드

    private func callout(_ step: TutorialCenter.Step) -> some View {
        let number = (tutorial.index ?? 0) + 1
        let total = TutorialCenter.steps.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(verbatim: "\(number) / \(total)")
                    .font(.display(.caption))
                    .monospacedDigit()
                    .foregroundStyle(Theme.muted)
                Spacer()
                TickCounter(count: number, total: total, width: 56)
            }
            Text(step.title)
                .font(.display(.headline))
            Text(step.message)
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !tutorial.isLastStep {
                    Button("Skip") { onFinish() }
                        .buttonStyle(.ruleCompact)
                        .accessibilityIdentifier("tutorial.skip")
                }
                Spacer()
                Button(tutorial.isLastStep ? "Done" : "Next") {
                    if tutorial.isLastStep {
                        onFinish()
                    } else {
                        tutorial.next()
                    }
                }
                .buttonStyle(.inkCompact)
                .accessibilityIdentifier("tutorial.next")
            }
            .padding(.top, 4)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.paper))
        .id(tutorial.index)
        .transition(.opacity)
    }
}

/// 설명 카드 위치: 대상 위아래 중 넓은 쪽에 둔다. 대상이 없으면 가운데,
/// 대상이 화면 대부분을 차지해 위아래 모두 자리가 없으면 대상 안쪽 아래에 겹쳐 둔다.
private struct CalloutLayout {
    var alignment: Alignment = .center
    var top: CGFloat
    var bottom: CGFloat
    /// 설명 카드가 비춘 영역 안쪽 아래에 겹쳐 놓였는지
    var overlapsHole = false
    /// 겹쳐 놓였을 때 비춘 영역에서 설명 카드가 차지하는 아래쪽 높이
    var reservedInHole: CGFloat = 0

    init(hole: CGRect?, size: CGSize, insets: EdgeInsets, gap: CGFloat, estimate: CGFloat) {
        top = insets.top + 8
        bottom = insets.bottom + 8
        guard let hole else { return }
        // 아래쪽은 탭 바와 홈 표시줄 위까지 덮어도 된다 (어둡게 가려진 곳이라).
        let above = hole.minY - insets.top
        let below = size.height - insets.bottom / 2 - hole.maxY
        if max(above, below) < estimate {
            alignment = .bottom
            bottom = max(size.height - hole.maxY + gap, insets.bottom + 8)
            overlapsHole = true
            reservedInHole = estimate + gap + (bottom - (size.height - hole.maxY))
        } else if below >= above {
            alignment = .top
            top = hole.maxY + gap
            bottom = insets.bottom / 2
        } else {
            alignment = .bottom
            bottom = size.height - hole.minY + gap
        }
    }
}

// MARK: - 손가락 동작

/// 단계의 손가락 동작들을 차례로 재생하고 반복한다. '동작 줄이기'를 켜 두면 첫 동작을 멈춘 모습으로 보여 준다.
private struct GestureHintLayer: View {
    let hints: [TutorialCenter.Hint]
    /// 비춘 영역
    let hole: CGRect
    /// 손가락이 움직일 영역 (비춘 곳에서 설명 카드에 가린 부분을 뺀 곳)
    let region: CGRect
    let frameOf: (TutorialCenter.Target) -> CGRect?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var start = Date()

    /// 동작 사이 쉬는 시간
    private let pause = 0.35

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let (hint, progress) = current(at: context.date)
            ZStack {
                switch hint {
                case .swipeUp:
                    swipeUp(progress)
                case .tap(let target, let point):
                    tap(at: location(point, in: target.flatMap(frameOf) ?? region), progress)
                case .pinch(let target):
                    pinch(in: (target.flatMap(frameOf) ?? region).intersection(region), progress)
                case .fill:
                    fill(progress)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func current(at date: Date) -> (TutorialCenter.Hint, Double) {
        guard !reduceMotion else { return (hints[0], 0.35) }
        let total = hints.reduce(0) { $0 + $1.duration + pause }
        var time = date.timeIntervalSince(start).truncatingRemainder(dividingBy: total)
        for hint in hints {
            if time < hint.duration { return (hint, time / hint.duration) }
            time -= hint.duration + pause
            if time < 0 { return (hint, 1) }
        }
        return (hints[0], 0)
    }

    private func location(_ point: UnitPoint, in rect: CGRect) -> CGPoint {
        let x = layoutDirection == .rightToLeft ? 1 - point.x : point.x
        return CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * point.y)
    }

    // MARK: 위로 쓸어 올리기

    @ViewBuilder
    private func swipeUp(_ p: Double) -> some View {
        let from = CGPoint(x: region.midX, y: region.minY + region.height * 0.72)
        let to = CGPoint(x: region.midX, y: region.minY + region.height * 0.24)
        let travel = ease((p - 0.16) / 0.52)
        let point = CGPoint(x: from.x, y: from.y + (to.y - from.y) * travel)
        let visibility = fadeIn(p, until: 0.12) * fadeOut(p, from: 0.76, to: 0.92)
        let card = hole.insetBy(dx: 6, dy: 6)
        // 손가락을 따라 올라가며 사라지는 카드 윤곽 (실제 카드 크기)
        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
            .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .frame(width: card.width, height: card.height)
            .position(x: card.midX, y: card.midY - (from.y - point.y) * 1.2)
            .opacity(travel > 0 ? (1 - travel) * visibility : 0)
        // 손가락이 지나온 자취
        Path { path in
            path.move(to: from)
            path.addLine(to: point)
        }
        .stroke(
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.7)], startPoint: UnitPoint(x: 0.5, y: 1), endPoint: UnitPoint(x: 0.5, y: 0)),
            style: StrokeStyle(lineWidth: 10, lineCap: .round)
        )
        .opacity(visibility)
        Fingertip(press: pressAmount(p, from: 0.1, to: 0.72))
            .position(point)
            .opacity(visibility)
    }

    // MARK: 누르기

    @ViewBuilder
    private func tap(at point: CGPoint, _ p: Double) -> some View {
        let ripple = ease((p - 0.28) / 0.5)
        Circle()
            .stroke(.white.opacity(0.9), lineWidth: 2)
            .frame(width: 30 + 74 * ripple, height: 30 + 74 * ripple)
            .position(point)
            .opacity(ripple > 0 ? 1 - ripple : 0)
        Fingertip(press: pressAmount(p, from: 0.22, to: 0.48))
            .position(point)
            .opacity(fadeIn(p, until: 0.15) * fadeOut(p, from: 0.72, to: 0.92))
    }

    // MARK: 핀치 (벌렸다가 오므리기)

    @ViewBuilder
    private func pinch(in rect: CGRect, _ p: Double) -> some View {
        let area = rect.isNull || rect.height < 60 ? region : rect
        let center = CGPoint(x: area.midX, y: area.midY)
        let open = ease((p - 0.1) / 0.32) - ease((p - 0.56) / 0.32)
        let distance = 26 + 82 * open
        let offset = distance / 1.414
        let visibility = fadeIn(p, until: 0.1) * fadeOut(p, from: 0.88, to: 1)
        ForEach([-1.0, 1.0], id: \.self) { sign in
            Fingertip(press: 1)
                .position(x: center.x + sign * offset, y: center.y - sign * offset)
                .opacity(visibility)
        }
    }

    // MARK: 눈금 차오르기

    @ViewBuilder
    private func fill(_ p: Double) -> some View {
        let start = CGPoint(x: region.minX + 20, y: region.maxY - 20)
        let width = (region.width - 40) * ease(p / 0.75)
        Capsule()
            .fill(.white)
            .frame(width: max(width, 2), height: 4)
            .shadow(color: .white, radius: 8)
            .shadow(color: .white.opacity(0.6), radius: 3)
            .position(x: start.x + width / 2, y: start.y)
            .opacity(fadeIn(p, until: 0.08) * fadeOut(p, from: 0.82, to: 1))
    }

    // MARK: 시간 곡선

    private func ease(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t * t * (3 - 2 * t)
    }

    private func fadeIn(_ p: Double, until end: Double) -> Double {
        ease(p / end)
    }

    private func fadeOut(_ p: Double, from start: Double, to end: Double) -> Double {
        1 - ease((p - start) / (end - start))
    }

    /// 누르고 있는 정도 (0 = 뗌, 1 = 누름)
    private func pressAmount(_ p: Double, from start: Double, to end: Double) -> Double {
        ease((p - start) / 0.08) * (1 - ease((p - end) / 0.08))
    }
}

/// 화면을 누르는 손가락 끝
private struct Fingertip: View {
    var press: Double

    var body: some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 1))
            .overlay(Circle().fill(.black.opacity(0.06)).padding(10))
            .frame(width: 44, height: 44)
            .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
            .scaleEffect(1 - 0.16 * press)
    }
}
