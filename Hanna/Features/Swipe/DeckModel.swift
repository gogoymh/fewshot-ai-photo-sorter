import Foundation
import GoogleMobileAds
import Observation
import Photos

enum DeckMode {
    /// 직접 분류: 칩 탭 = 분류, 위로 스와이프 = 건너뛰기
    case labeling
    /// 확인: AI가 분류한 사진을 한 장씩 보여 준다. 위로 스와이프 = AI 분류가 맞음, 다른 칩 탭 = 수정
    case review
}

struct DeckPrediction: Equatable {
    let classID: UUID
    let confidence: Double
}

enum DeckCard: Identifiable {
    case photo(asset: PHAsset, prediction: DeckPrediction?)
    case ad(id: UUID, ad: NativeAd)
    /// AdMob 광고가 없을 때 광고 자리에 대신 넣는 Pro 안내 카드
    case promo(id: UUID)

    var id: String {
        switch self {
        case .photo(let asset, _): asset.localIdentifier
        case .ad(let id, _): id.uuidString
        case .promo(let id): id.uuidString
        }
    }

    var asset: PHAsset? {
        if case .photo(let asset, _) = self { return asset }
        return nil
    }

    var prediction: DeckPrediction? {
        if case .photo(_, let prediction) = self { return prediction }
        return nil
    }

    /// 사진이 아닌 카드 (AdMob 광고 또는 Pro 안내)
    var isAd: Bool {
        switch self {
        case .photo: false
        case .ad, .promo: true
        }
    }

    var isNativeAd: Bool {
        if case .ad = self { return true }
        return false
    }
}

/// 스와이프 덱의 카드 목록과 동작(분류/건너뛰기/승인/되돌리기/광고 삽입)
@Observable
final class DeckModel {
    let mode: DeckMode

    private(set) var cards: [DeckCard] = []
    private(set) var isExhausted = false
    /// 이번 세션에서 처리한 장수
    private(set) var sessionCount = 0

    var top: DeckCard? { cards.first }
    var canUndo: Bool { !history.isEmpty }

    private struct HistoryEntry {
        let card: DeckCard
        let snapshot: AssetRecordSnapshot
    }

    @ObservationIgnored private var history: [HistoryEntry] = []
    /// 분류 덱이 보관함을 훑기 시작한 위치 (날짜로 이동하면 바뀐다). 끝까지 가면 처음으로 돌아와 여기까지 훑는다.
    @ObservationIgnored private var origin = 0
    /// origin부터 훑은 장수
    @ObservationIgnored private var cursor = 0
    @ObservationIgnored private var seen: Set<String> = []

    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let labels: LabelStore
    @ObservationIgnored private let ads: AdManager
    @ObservationIgnored private let purchases: PurchaseManager

    private static let bufferSize = 4

    init(mode: DeckMode, library: PhotoLibrary, labels: LabelStore, ads: AdManager, purchases: PurchaseManager) {
        self.mode = mode
        self.library = library
        self.labels = labels
        self.ads = ads
        self.purchases = purchases
    }

    // MARK: - 채우기

    func reload() {
        cards = []
        history = []
        origin = 0
        cursor = 0
        seen = []
        fill()
    }

    /// 분류 덱: 보관함의 이 위치(최신순)부터 보여 준다.
    /// 지나친 사진은 건너뛰기로 표시하지 않으므로 미분류로 남고, 덱이 한 바퀴 돌면 다시 나온다.
    func jump(to index: Int) {
        guard mode == .labeling else { return }
        cards.removeAll { !$0.isAd }
        origin = index
        cursor = 0
        seen = []
        isExhausted = false
        fill()
    }

    /// 보관함이 바뀌었을 때. 보고 있는 카드는 두고 새 사진을 찾을 수 있게 처음부터 다시 훑는다.
    func libraryChanged() {
        cards.removeAll { card in
            guard let asset = card.asset else { return false }
            return library.asset(id: asset.localIdentifier) == nil
        }
        cursor = 0
        fill()
    }

    /// 갤러리에서 분류·건너뜀을 취소한 사진이 덱에 다시 나오도록, 이미 본 목록에서 아직 처리되지 않은 사진을 뺀다.
    func returnUnhandledToDeck() {
        guard mode == .labeling, !seen.isEmpty else { return }
        let showing = Set(cards.compactMap { $0.asset?.localIdentifier })
        let records = labels.records(for: Array(seen.subtracting(showing)))
        seen = seen.filter { showing.contains($0) || records[$0]?.isHandledForLabeling == true }
        cursor = 0
        isExhausted = false
        fill()
    }

    /// 자동 분류 예측이 갱신됐을 때 (검수 덱)
    func predictionsChanged() {
        guard mode == .review else { return }
        let ids = cards.compactMap { $0.asset?.localIdentifier }
        let records = labels.records(for: ids)
        cards = cards.compactMap { card in
            guard case .photo(let asset, _) = card else { return card }
            guard let record = records[asset.localIdentifier], let classID = record.reviewClassID else { return nil }
            return .photo(asset: asset, prediction: DeckPrediction(classID: classID, confidence: record.predictionConfidence))
        }
        fill()
    }

    func fill() {
        switch mode {
        case .labeling: fillLabeling()
        case .review: fillReview()
        }
    }

    private var photoCount: Int { cards.filter { !$0.isAd }.count }

    private func fillLabeling() {
        let assets = library.assets
        let total = assets.count
        while photoCount < Self.bufferSize, cursor < total {
            let end = min(cursor + 40, total)
            let batch = (cursor..<end).map { assets.object(at: (origin + $0) % total) }
            let records = labels.records(for: batch.map(\.localIdentifier))

            var consumed = 0
            for asset in batch {
                guard photoCount < Self.bufferSize else { break }
                consumed += 1
                let id = asset.localIdentifier
                if seen.contains(id) { continue }
                if let record = records[id], record.isHandledForLabeling { continue }
                seen.insert(id)
                cards.append(.photo(asset: asset, prediction: nil))
            }
            cursor += consumed
        }
        isExhausted = cards.isEmpty && cursor >= total
    }

    private func fillReview() {
        let needed = Self.bufferSize - photoCount
        guard needed > 0 else {
            isExhausted = false
            return
        }
        // 보관함에서 지워진 사진을 만나면 목록에서 빼고 그만큼 다시 가져온다.
        for _ in 0..<5 {
            let missing = Self.bufferSize - photoCount
            guard missing > 0 else { break }
            let shown = Set(cards.compactMap { $0.asset?.localIdentifier })
            let records = labels.pendingReviewRecords(limit: missing + shown.count)
                .filter { !shown.contains($0.assetID) }
                .prefix(missing)
            let assets = library.assets(ids: records.map(\.assetID))
            var dropped = false
            for record in records {
                guard let classID = record.reviewClassID else { continue }
                guard let asset = assets[record.assetID] else {
                    labels.forgetMissingAsset(assetID: record.assetID)
                    dropped = true
                    continue
                }
                cards.append(.photo(asset: asset, prediction: DeckPrediction(classID: classID, confidence: record.predictionConfidence)))
            }
            if !dropped { break }
        }
        isExhausted = cards.isEmpty
    }

    /// 사진을 넘긴 덱에만 광고를 넣는다. 보고 있지 않은 탭의 덱이 다시 채워지면서 광고를 가져가지 않게 한다.
    private func insertAdIfDue() {
        guard !purchases.isPro,
              !cards.isEmpty,
              !cards.contains(where: \.isAd),
              let cardAd = ads.takeCardAdIfDue() else { return }
        let card: DeckCard
        switch cardAd {
        case .native(let ad): card = .ad(id: UUID(), ad: ad)
        case .promo: card = .promo(id: UUID())
        }
        cards.insert(card, at: min(1, cards.count))
    }

    // MARK: - 동작

    /// 맨 위 카드를 이 클래스로 분류한다.
    func label(_ classID: UUID) {
        guard case .photo(let asset, let prediction)? = cards.first else { return }
        let source: LabelSource
        switch mode {
        case .labeling: source = .manual
        case .review: source = prediction?.classID == classID ? .reviewAccepted : .reviewCorrected
        }
        let snapshot = labels.setLabel(asset: asset, classID: classID, source: source)
        advance(snapshot: snapshot)
    }

    /// 검수 덱: AI 예측을 승인한다.
    func accept() {
        guard let prediction = cards.first?.prediction else { return }
        label(prediction.classID)
    }

    /// 분류하지 않고 넘긴다.
    func skip() {
        guard case .photo(let asset, _)? = cards.first else { return }
        let snapshot = labels.skip(asset: asset)
        advance(snapshot: snapshot)
    }

    func dismissAd() {
        guard cards.first?.isAd == true else { return }
        cards.removeFirst()
        fill()
    }

    func undo() {
        guard let entry = history.popLast() else { return }
        labels.restore(entry.snapshot)
        cards.removeAll { $0.id == entry.card.id }
        cards.insert(entry.card, at: 0)
        sessionCount = max(0, sessionCount - 1)
        isExhausted = false
    }

    private func advance(snapshot: AssetRecordSnapshot) {
        let card = cards.removeFirst()
        history.append(HistoryEntry(card: card, snapshot: snapshot))
        if history.count > 30 { history.removeFirst(history.count - 30) }
        sessionCount += 1
        ads.notePhotoPassed()
        fill()
        insertAdIfDue()
    }
}
