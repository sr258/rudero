import Foundation
import Observation
import OSLog
import StoreKit

/// One tip offered on the support page (UC-25 AC1). `displayPrice` comes from the App Store.
struct TipProduct: Equatable, Identifiable, Sendable {
    var id: String
    var displayName: String
    var displayPrice: String
    var price: Decimal

    static let smallID = "de.rettig.rower.tip.small"
    static let mediumID = "de.rettig.rower.tip.medium"
    static let largeID = "de.rettig.rower.tip.large"
    static let ids = [smallID, mediumID, largeID]
}

enum TipPurchaseResult: Equatable, Sendable {
    case success, pending, cancelled
}

/// The App Store as `TipJar` sees it; a StoreKit 2 adapter in the app, a fake in tests and for `-tipStore fake`.
@MainActor
protocol TipStoreClient: AnyObject {
    var canMakePayments: Bool { get }
    func products() async throws -> [TipProduct]
    func purchase(_ id: String) async throws -> TipPurchaseResult
    /// Yields once for every transaction that arrives outside of a running `purchase` (Ask to Buy
    /// approvals, purchases of an earlier launch). The adapter has finished the transaction by then.
    var updates: AsyncStream<Void> { get }
}

/// What the support page shows (UC-25 AC5). A thank-you after a purchase is `TipJar.thanks`.
enum TipJarState: Equatable, Sendable {
    case loading
    /// Purchases are turned off on this device.
    case restricted
    /// The App Store is not reachable or returned no products.
    case unavailable
    case loaded
    case purchasing(String)
    /// Ask to Buy: waiting for approval.
    case pending
}

enum TipJarRules {
    /// The tips are shown (and tappable unless a purchase runs) in these states.
    static func showsTips(_ state: TipJarState) -> Bool {
        switch state {
        case .loaded, .purchasing, .pending: true
        case .loading, .restricted, .unavailable: false
        }
    }

    /// Buttons are disabled while a purchase is running.
    static func tipsEnabled(_ state: TipJarState) -> Bool {
        if case .purchasing = state { return false }
        return showsTips(state)
    }

    static func sorted(_ products: [TipProduct]) -> [TipProduct] {
        products.sorted { $0.price < $1.price }
    }
}

@MainActor @Observable
final class TipJar {
    private(set) var state: TipJarState = .loading
    private(set) var products: [TipProduct] = []
    /// A purchase succeeded: the "Thank you!" alert shows while set.
    var thanks = false

    @ObservationIgnored private let client: TipStoreClient
    @ObservationIgnored private var loading = false

    init(client: TipStoreClient) {
        self.client = client
    }

    func load() async {
        guard !loading else { return }
        guard client.canMakePayments else {
            state = .restricted
            return
        }
        loading = true
        defer { loading = false }
        state = .loading
        do {
            let loaded = TipJarRules.sorted(try await client.products())
            products = loaded
            state = loaded.isEmpty ? .unavailable : .loaded
        } catch {
            state = .unavailable
        }
    }

    func buy(_ id: String) async {
        guard TipJarRules.tipsEnabled(state) else { return }
        state = .purchasing(id)
        do {
            switch try await client.purchase(id) {
            case .success:
                thanks = true
                state = .loaded
            case .pending: state = .pending
            case .cancelled: state = .loaded
            }
        } catch {
            // The user tapped: a failure must be visible (UC-25 AC5). "Try Again" reloads the tips.
            state = .unavailable
        }
    }

    /// Runs for the whole app lifetime (started in `RowerApp`): the client finishes transactions;
    /// an approved Ask to Buy purchase thanks the user.
    func listen() async {
        for await _ in client.updates {
            if state == .pending {
                state = .loaded
                thanks = true
            }
        }
    }
}

/// StoreKit 2 adapter. Needs iOS 15 / macOS 12, below the deployment targets.
@MainActor
final class StoreKitTipClient: TipStoreClient {
    private static let log = Logger(subsystem: "de.rettig.rower", category: "tips")
    private var storeProducts: [String: Product] = [:]

    var canMakePayments: Bool { AppStore.canMakePayments }

    func products() async throws -> [TipProduct] {
        let found = try await Product.products(for: TipProduct.ids)
        storeProducts = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        return found.map {
            TipProduct(id: $0.id, displayName: $0.displayName, displayPrice: $0.displayPrice, price: $0.price)
        }
    }

    func purchase(_ id: String) async throws -> TipPurchaseResult {
        guard let product = storeProducts[id] else { throw TipError.unknownProduct }
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch StoreKitError.userCancelled {
            return .cancelled
        }
        switch result {
        case .success(let verification):
            await Self.finish(verification)
            return .success
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    var updates: AsyncStream<Void> {
        AsyncStream { continuation in
            let task = Task {
                for await verification in Transaction.updates {
                    await Self.finish(verification)
                    continuation.yield()
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Verified and unverified transactions are finished; unverified ones are logged (nothing is unlocked anyway).
    private static func finish(_ verification: VerificationResult<Transaction>) async {
        switch verification {
        case .verified(let transaction):
            await transaction.finish()
        case .unverified(let transaction, let error):
            log.error("Unverified tip transaction \(transaction.id): \(String(describing: error))")
            await transaction.finish()
        }
    }

    enum TipError: Error { case unknownProduct }
}

#if DEBUG
/// `-tipStore fake` and the unit tests: three tips (2/5/10 €), scripted answers.
@MainActor
final class FakeTipStoreClient: TipStoreClient {
    var canMakePayments = true
    var productList = FakeTipStoreClient.threeTips
    var productsError: Error?
    var purchaseResult: TipPurchaseResult = .success
    var purchaseError: Error?
    private(set) var purchased: [String] = []
    private var continuation: AsyncStream<Void>.Continuation?
    private(set) lazy var updates: AsyncStream<Void> = AsyncStream { self.continuation = $0 }

    struct Failure: Error {}

    static let threeTips = [
        TipProduct(id: TipProduct.largeID, displayName: "Large Tip", displayPrice: "€10.00", price: 10),
        TipProduct(id: TipProduct.smallID, displayName: "Small Tip", displayPrice: "€2.00", price: 2),
        TipProduct(id: TipProduct.mediumID, displayName: "Medium Tip", displayPrice: "€5.00", price: 5),
    ]

    func products() async throws -> [TipProduct] {
        if let productsError { throw productsError }
        return productList
    }

    func purchase(_ id: String) async throws -> TipPurchaseResult {
        purchased.append(id)
        if let purchaseError { throw purchaseError }
        return purchaseResult
    }

    func sendUpdate() { continuation?.yield() }
}
#endif
