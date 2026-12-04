import Foundation
import Observation
import OSLog
import StoreKit

/// StoreKit 2 기반 Pro 구매/구독 관리
///
/// - Pro 월간/연간 구독 (연간은 7일 무료 체험)
/// - Pro 평생 이용권 (비소모성)
/// 어느 것이든 유효하면 Pro로 본다.
@Observable
final class PurchaseManager {
    private(set) var products: [Product] = []
    private(set) var isPro = false
    private(set) var activeProductID: String?
    private(set) var isLoadingProducts = false
    private(set) var isPurchasing = false
    var errorMessage: String?

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.bundleID, category: "Purchases")

    init() {
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
        Task { await refreshEntitlements() }
    }

    /// 지금 Pro가 자동 갱신 구독인지 (평생 이용권이 아니라)
    var hasSubscription: Bool {
        activeProductID == AppConfig.Products.monthly || activeProductID == AppConfig.Products.yearly
    }

    var monthly: Product? { products.first { $0.id == AppConfig.Products.monthly } }
    var yearly: Product? { products.first { $0.id == AppConfig.Products.yearly } }
    var lifetime: Product? { products.first { $0.id == AppConfig.Products.lifetime } }

    func loadProducts() async {
        guard products.isEmpty, !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            products = try await Product.products(for: AppConfig.Products.all)
                .sorted { $0.price < $1.price }
        } catch {
            logger.error("상품 불러오기 실패: \(error.localizedDescription)")
            errorMessage = String(localized: "Couldn't load products. Please try again later.")
        }
    }

    /// 구매에 성공하면 true
    func purchase(_ product: Product) async -> Bool {
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    errorMessage = String(localized: "Couldn't verify the purchase.")
                    return false
                }
                await transaction.finish()
                await refreshEntitlements()
                return isPro
            case .pending:
                errorMessage = String(localized: "Waiting for payment approval. Pro will turn on automatically once approved.")
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            logger.error("구매 실패: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            return false
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
        } catch {
            logger.error("구매 복원 실패: \(error.localizedDescription)")
        }
        await refreshEntitlements()
        if !isPro {
            errorMessage = String(localized: "No purchases to restore.")
        }
    }

    func refreshEntitlements() async {
        var activeID: String?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  AppConfig.Products.all.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            if let expiration = transaction.expirationDate, expiration < .now { continue }
            activeID = transaction.productID
            if transaction.productType == .nonConsumable { break }
        }
        #if DEBUG
        // UI 테스트: 결제 없이 Pro 동작(자동 확정, 광고 없음)을 확인한다. (개발 빌드에서만)
        if ProcessInfo.processInfo.arguments.contains("-debugPro") { activeID = activeID ?? AppConfig.Products.lifetime }
        #endif
        activeProductID = activeID
        isPro = activeID != nil
    }

    private func handle(_ update: VerificationResult<Transaction>) async {
        if case .verified(let transaction) = update {
            await transaction.finish()
        }
        await refreshEntitlements()
    }
}

extension Product {
    /// 상품 이름 옆에 보이는 기간 ("Yearly", "Lifetime" 등)
    var periodLabel: String {
        guard let period = subscription?.subscriptionPeriod else {
            return String(localized: "Lifetime", comment: "One-time purchase product")
        }
        switch period.unit {
        case .day where period.value == 7, .week:
            return String(localized: "Weekly", comment: "Subscription period")
        case .day:
            return String(localized: "\(period.value) days", comment: "Subscription period")
        case .month where period.value == 1:
            return String(localized: "Monthly", comment: "Subscription period")
        case .month:
            return String(localized: "\(period.value) months", comment: "Subscription period")
        case .year:
            return String(localized: "Yearly", comment: "Subscription period")
        @unknown default:
            return ""
        }
    }

    var hasFreeTrial: Bool {
        subscription?.introductoryOffer?.paymentMode == .freeTrial
    }

    /// 연간 상품의 월 환산 가격
    var monthlyEquivalent: String? {
        guard let period = subscription?.subscriptionPeriod, period.unit == .year else { return nil }
        let monthly = price / Decimal(12 * period.value)
        return monthly.formatted(priceFormatStyle)
    }
}
