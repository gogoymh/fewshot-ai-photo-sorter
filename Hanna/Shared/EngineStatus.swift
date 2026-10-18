import Foundation

/// 자동 분류 상태를 화면에 보여 줄 때 쓰는 문구와 진행률 (검토 탭 배너, 갤러리)
extension ClassificationEngine {
    var statusTitle: String {
        switch phase {
        case .idle: String(localized: "AI auto-sorting is on")
        case .preparing: String(localized: "Preparing AI…")
        case .learning(let done, let total): String(localized: "Learning from samples \(done)/\(total)")
        case .classifying(let done, let total): String(localized: "AI is sorting \(done)/\(total)")
        }
    }

    /// 학습·분류 중일 때의 진행률 (0...1)
    var statusProgress: Double? {
        switch phase {
        case .learning(let done, let total), .classifying(let done, let total):
            total > 0 ? Double(done) / Double(total) : nil
        default:
            nil
        }
    }
}
