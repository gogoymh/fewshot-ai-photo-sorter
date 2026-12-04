import SwiftUI

/// 카드 아래의 클래스 칩들. 탭하면 그 클래스로 분류된다.
struct ClassChipBar: View {
    let classes: [PhotoClass]
    /// 검수 모드에서 AI가 예측한 클래스
    var prediction: DeckPrediction?
    /// 자동 분류 전: 클래스별 샘플 수 / 필요 수
    var sampleProgress: (counts: [UUID: Int], required: Int)?
    var isDisabled = false
    let onSelect: (PhotoClass) -> Void
    var onAdd: (() -> Void)?
    /// 분류 덱에서만 true: 튜토리얼이 첫 칩을 누르는 모습을 보여 줄 수 있게 위치를 알린다.
    var marksTutorialTarget = false
    /// 강조한 칩이 바뀔 때 햅틱. 사진 보기처럼 넘길 때마다 칩이 바뀌는 곳에서는 끈다.
    var playsPredictionFeedback = true

    var body: some View {
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ForEach(Array(classes.enumerated()), id: \.element.id) { index, photoClass in
                chip(for: photoClass)
                    .accessibilityIdentifier("chip.\(index)")
                    .tutorialTarget(marksTutorialTarget && index == 0 ? .firstChip : nil)
            }
            if let onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                                .strokeBorder(Theme.rule, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        )
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.muted)
                .accessibilityLabel("Add class")
            }
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.4 : 1)
        .sensoryFeedback(.selection, trigger: playsPredictionFeedback ? prediction : nil)
    }

    private func chip(for photoClass: PhotoClass) -> some View {
        let isPredicted = prediction?.classID == photoClass.id
        let shape = RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
        return Button {
            onSelect(photoClass)
        } label: {
            HStack(spacing: 8) {
                ClassGlyph(photoClass)
                    .font(.subheadline.weight(.medium))
                    .frame(minWidth: 18)
                Text(photoClass.name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                if isPredicted, let prediction, prediction.confidence > 0, prediction.confidence < 0.999 {
                    Text(prediction.confidence, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.weight(.semibold).width(.expanded))
                        .monospacedDigit()
                        .opacity(0.7)
                } else if let sampleProgress {
                    let count = sampleProgress.counts[photoClass.id] ?? 0
                    if count < sampleProgress.required {
                        TickCounter(count: count, total: sampleProgress.required)
                            .opacity(0.8)
                            .accessibilityLabel(Text("\(count)/\(sampleProgress.required)"))
                    }
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .foregroundStyle(isPredicted ? Theme.paper : Theme.ink)
            .background(shape.fill(isPredicted ? Theme.ink : Theme.surface))
            .overlay(shape.strokeBorder(Theme.rule, lineWidth: isPredicted ? 0 : 1))
            .animation(.easeOut(duration: 0.2), value: isPredicted)
        }
        .buttonStyle(ChipPressStyle())
        .accessibilityLabel(isPredicted ? String(localized: "\(photoClass.name), AI suggestion") : photoClass.name)
    }
}

private struct ChipPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
