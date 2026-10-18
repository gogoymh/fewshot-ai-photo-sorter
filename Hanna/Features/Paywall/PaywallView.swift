import StoreKit
import SwiftUI

/// Pro 업그레이드 화면
struct PaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseManager.self) private var purchases
    @Environment(AdManager.self) private var ads

    @State private var selectedID: String?
    /// 결제가 끝나 Pro가 켜졌음을 잠깐 보여 준 뒤 닫는다.
    @State private var didPurchase = false

    private var benefits: [(symbol: String, title: String, detail: String)] {
        [
            ("nosign", String(localized: "No ads"), String(localized: "Swipe through your photos without interruptions.")),
            ("square.grid.3x3.fill", String(localized: "Unlimited classes"), String(localized: "The free plan includes up to \(AppConfig.Free.maxClasses) classes.")),
            ("sparkles", String(localized: "Unlimited auto-sorting"), String(localized: "The free plan keeps up to \(AppConfig.Free.maxPendingReview) AI picks waiting for your review. Pro sorts all your photos at once and puts them straight into their classes, no review needed.")),
            ("bolt.batteryblock.fill", String(localized: "Background sorting while charging"), String(localized: "Your remaining photos get sorted overnight while your phone charges.")),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    benefitList
                    if purchases.isPro {
                        Label("You're using Pro", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                    } else {
                        productList
                        legalNotice
                    }
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                if !purchases.isPro { purchaseBar }
            }
            // 결제 확인 중에는 다른 버튼을 누르거나 화면을 닫을 수 없게 하고, 진행 중임을 분명히 보여 준다.
            .disabled(purchases.isPurchasing || didPurchase)
            .overlay {
                if purchases.isPurchasing || didPurchase { purchaseStatus }
            }
            .animation(.easeInOut(duration: 0.2), value: purchases.isPurchasing)
            .animation(.easeInOut(duration: 0.2), value: didPurchase)
            .interactiveDismissDisabled(purchases.isPurchasing || didPurchase)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
            }
            .task {
                await purchases.loadProducts()
                if selectedID == nil { selectedID = purchases.yearly?.id ?? purchases.products.first?.id }
            }
            .alert(
                "Notice",
                isPresented: Binding(get: { purchases.errorMessage != nil }, set: { if !$0 { purchases.errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(purchases.errorMessage ?? "")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            EmbeddingFigure()
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .padding(.bottom, 12)
            Text(verbatim: "\(Bundle.main.displayName) Pro")
                .font(.display(.largeTitle))
            Text("Organize your photos with no ads and no limits")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
        }
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(benefits, id: \.title) { benefit in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: benefit.symbol)
                        .font(.body)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: benefit.title).font(.subheadline.weight(.semibold))
                        Text(verbatim: benefit.detail).font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .top) { Rectangle().fill(Theme.rule).frame(height: 1) }
            }
        }
    }

    @ViewBuilder
    private var productList: some View {
        if purchases.products.isEmpty {
            if purchases.isLoadingProducts {
                ProgressView().padding()
            } else {
                Text("Couldn't load products.\nCheck your App Store connection.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        } else {
            VStack(spacing: 12) {
                ForEach(orderedProducts) { product in
                    productRow(product)
                }
            }
        }
    }

    /// 연간 → 월간 → 평생 순서
    private var orderedProducts: [Product] {
        [purchases.yearly, purchases.monthly, purchases.lifetime].compactMap { $0 }
    }

    private func productRow(_ product: Product) -> some View {
        let isSelected = selectedID == product.id
        return Button {
            selectedID = product.id
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.ink : Theme.rule)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: product.periodLabel).font(.display(.subheadline))
                        if product.hasFreeTrial {
                            badge("7-day free trial")
                        }
                        if product.type == .nonConsumable {
                            badge("One-time purchase")
                        }
                    }
                    if let monthly = product.monthlyEquivalent {
                        Text("Just \(monthly) a month").font(.caption).foregroundStyle(Theme.muted)
                    } else if product.type == .nonConsumable {
                        Text("Yours forever, no subscription").font(.caption).foregroundStyle(Theme.muted)
                    }
                }
                Spacer()
                Text(product.displayPrice).font(.display(.headline)).monospacedDigit()
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                    .strokeBorder(isSelected ? Theme.ink : Theme.rule, lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badge(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.ink.opacity(0.4), lineWidth: 1))
    }

    /// 자동 갱신 구독 고지와 이용약관·개인정보처리방침 링크 (App Store 심사 필수)
    private var legalNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Subscriptions renew automatically unless canceled at least 24 hours before the current period ends. Payment is charged to your Apple Account. You can manage or cancel anytime in your App Store account settings.")
                .font(.caption2)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Link("Terms of Use", destination: AppConfig.Links.termsOfUse)
                Link("Privacy Policy", destination: AppConfig.Links.privacyPolicy)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink)
        }
    }

    private var purchaseBar: some View {
        VStack(spacing: 10) {
            Button {
                Task { await buy() }
            } label: {
                if purchases.isPurchasing {
                    ProgressView().tint(Theme.paper)
                } else {
                    Text(verbatim: buttonTitle)
                }
            }
            .buttonStyle(.ink)
            .disabled(selectedProduct == nil || purchases.isPurchasing)

            HStack(spacing: 16) {
                Button("Restore Purchases") { Task { await purchases.restore() } }
                Text(verbatim: "·").foregroundStyle(.tertiary)
                Text("Cancel anytime in the App Store")
            }
            .font(.caption)
            .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .background(.bar)
    }

    private var selectedProduct: Product? {
        purchases.products.first { $0.id == selectedID }
    }

    private var buttonTitle: String {
        guard let product = selectedProduct else { return String(localized: "Continue") }
        if product.hasFreeTrial { return String(localized: "Start 7-day free trial") }
        return String(localized: "Get Pro for \(product.displayPrice)")
    }

    /// 결제 확인 중이거나 막 끝났을 때 화면 전체를 덮는 안내
    private var purchaseStatus: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                if didPurchase {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.ink)
                    Text("Pro is active")
                        .font(.display(.title3))
                    Text("No ads · Unlimited classes · Unlimited auto-sorting")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                } else {
                    ProgressView()
                        .controlSize(.large)
                    Text("Confirming your purchase…")
                        .font(.headline)
                }
            }
            .padding(28)
            .frame(maxWidth: 300)
            .background(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous).fill(Theme.paper))
            .accessibilityElement(children: .combine)
        }
        .transition(.opacity)
    }

    private func buy() async {
        guard let product = selectedProduct else { return }
        if await purchases.purchase(product) {
            ads.discardAll()
            didPurchase = true
            try? await Task.sleep(for: .seconds(1.6))
            dismiss()
        }
    }
}

extension Bundle {
    /// 홈 화면에 보이는 앱 이름 (Config/App.xcconfig의 APP_DISPLAY_NAME)
    var displayName: String {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "Albumate"
    }
}
