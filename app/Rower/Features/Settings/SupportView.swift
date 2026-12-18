import SwiftUI

/// The page "Support the App" (UC-25 AC1, AC2, AC5): plain values, so the gallery shows every state.
struct SupportView: View {
    var state: TipJarState = .loaded
    var products: [TipProduct] = []
    var thanks = false
    var onBuy: (String) -> Void = { _ in }
    var onRetry: () -> Void = {}
    var onDismissThanks: () -> Void = {}

    var body: some View {
        Form {
            Section {
                Text("Rudero is free, open source and has no ads. If it helps your training, a tip helps pay for its yearly developer fee.")
            }
            switch state {
            case .restricted:
                Section { Text("Purchases are turned off on this device.") }
            case .unavailable:
                Section {
                    Text("The App Store is not reachable. Try again later.")
                    Button("Try Again", action: onRetry)
                        .accessibilityIdentifier("support.retry")
                }
            case .loading:
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Loading…")
                    }
                }
            case .pending:
                Section { Text("Waiting for approval.") }
            case .loaded, .purchasing:
                EmptyView()
            }
            if TipJarRules.showsTips(state) {
                Section {
                    ForEach(products) { product in
                        Button { onBuy(product.id) } label: {
                            HStack {
                                Text(verbatim: product.displayName)
                                Spacer()
                                if state == .purchasing(product.id) {
                                    ProgressView()
                                } else {
                                    Text(verbatim: product.displayPrice).fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .disabled(!TipJarRules.tipsEnabled(state))
                        .accessibilityIdentifier("support.tip.\(product.id.split(separator: ".").last ?? "")")
                    }
                } footer: {
                    Text("Tips are one-time purchases and unlock nothing.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Support the App"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .alert("Thank you!", isPresented: Binding(get: { thanks }, set: { if !$0 { onDismissThanks() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your tip helps keep Rudero alive.")
        }
    }
}

/// `SupportView` bound to the app's `TipJar`; loads the products when it opens.
struct SupportScreen: View {
    @Environment(TipJar.self) private var jar: TipJar?

    var body: some View {
        if let jar {
            SupportView(state: jar.state, products: jar.products, thanks: jar.thanks,
                        onBuy: { id in Task { await jar.buy(id) } },
                        onRetry: { Task { await jar.load() } },
                        onDismissThanks: { jar.thanks = false })
                .task {
                    if !TipJarRules.showsTips(jar.state) { await jar.load() }
                }
        }
    }
}

#if DEBUG
/// Fixture for previews and the gallery; prices as in `Tips.storekit`.
enum FakeTipProducts {
    static let three = [
        TipProduct(id: TipProduct.smallID, displayName: "Small Tip", displayPrice: "€2.00", price: 2),
        TipProduct(id: TipProduct.mediumID, displayName: "Medium Tip", displayPrice: "€5.00", price: 5),
        TipProduct(id: TipProduct.largeID, displayName: "Large Tip", displayPrice: "€10.00", price: 10),
    ]
}

#Preview("Support: loaded") { NavigationStack { SupportView(products: FakeTipProducts.three) } }
#Preview("Support: loading") { NavigationStack { SupportView(state: .loading, products: []) } }
#Preview("Support: restricted") { NavigationStack { SupportView(state: .restricted, products: []) } }
#Preview("Support: unavailable") { NavigationStack { SupportView(state: .unavailable, products: []) } }
#Preview("Support: pending") { NavigationStack { SupportView(state: .pending, products: FakeTipProducts.three) } }
#Preview("Support: purchasing") { NavigationStack { SupportView(state: .purchasing(TipProduct.mediumID), products: FakeTipProducts.three) } }
#Preview("Support: loaded, 320 pt") { NavigationStack { SupportView(products: FakeTipProducts.three).frame(width: 320) } }
#Preview("Support: thank you") { NavigationStack { SupportView(products: FakeTipProducts.three, thanks: true) } }
#endif
