import Foundation
import Testing
@testable import Rower

@MainActor
struct TipJarTests {
    private func make(_ configure: (FakeTipStoreClient) -> Void = { _ in }) -> (TipJar, FakeTipStoreClient) {
        let client = FakeTipStoreClient()
        configure(client)
        return (TipJar(client: client), client)
    }

    @Test func restrictedWhenPurchasesAreOff() async {
        let (jar, _) = make { $0.canMakePayments = false }
        await jar.load()
        #expect(jar.state == .restricted)
    }

    @Test func productsAreSortedByPrice() async {
        let (jar, _) = make()
        await jar.load()
        #expect(jar.state == .loaded)
        #expect(jar.products.map(\.id) == [TipProduct.smallID, TipProduct.mediumID, TipProduct.largeID])
    }

    @Test func loadFailureThenRetry() async {
        let (jar, client) = make { $0.productsError = FakeTipStoreClient.Failure() }
        await jar.load()
        #expect(jar.state == .unavailable)
        client.productsError = nil
        await jar.load()
        #expect(jar.state == .loaded)
        #expect(jar.products.count == 3)
    }

    @Test func noProductsIsUnavailable() async {
        let (jar, _) = make { $0.productList = [] }
        await jar.load()
        #expect(jar.state == .unavailable)
    }

    @Test func successSetsThanks() async {
        let (jar, client) = make()
        await jar.load()
        await jar.buy(TipProduct.mediumID)
        #expect(client.purchased == [TipProduct.mediumID])
        #expect(jar.thanks)
        #expect(jar.state == .loaded)
    }

    @Test func pendingShowsWaitingAndKeepsTips() async {
        let (jar, _) = make { $0.purchaseResult = .pending }
        await jar.load()
        await jar.buy(TipProduct.smallID)
        #expect(jar.state == .pending)
        #expect(!jar.thanks)
        #expect(TipJarRules.tipsEnabled(jar.state))
    }

    @Test func cancelledShowsNothing() async {
        let (jar, _) = make { $0.purchaseResult = .cancelled }
        await jar.load()
        await jar.buy(TipProduct.smallID)
        #expect(jar.state == .loaded)
        #expect(!jar.thanks)
    }

    @Test func failedPurchaseIsVisibleAndRetryRestoresTips() async {
        let (jar, client) = make { $0.purchaseError = FakeTipStoreClient.Failure() }
        await jar.load()
        await jar.buy(TipProduct.smallID)
        #expect(jar.state == .unavailable)
        #expect(!jar.thanks)
        client.purchaseError = nil
        await jar.load()
        #expect(jar.state == .loaded)
        #expect(TipJarRules.tipsEnabled(jar.state))
    }

    @Test func buttonsAreDisabledWhilePurchasing() {
        #expect(!TipJarRules.tipsEnabled(.purchasing(TipProduct.smallID)))
        #expect(TipJarRules.tipsEnabled(.loaded))
        #expect(!TipJarRules.tipsEnabled(.loading))
        #expect(!TipJarRules.tipsEnabled(.restricted))
        #expect(!TipJarRules.tipsEnabled(.unavailable))
        #expect(TipJarRules.showsTips(.purchasing(TipProduct.smallID)))
    }

    @Test func buyIsIgnoredBeforeProductsLoaded() async {
        let (jar, client) = make()
        await jar.buy(TipProduct.smallID)
        #expect(client.purchased.isEmpty)
    }

    @Test func approvedAskToBuyThanks() async {
        let (jar, client) = make { $0.purchaseResult = .pending }
        await jar.load()
        await jar.buy(TipProduct.smallID)
        let listener = Task { await jar.listen() }
        await Task.yield()
        await Task.yield()
        client.sendUpdate()
        for _ in 0..<20 where !jar.thanks { await Task.yield() }
        listener.cancel()
        #expect(jar.thanks)
        #expect(jar.state == .loaded)
    }

    @Test func fakeStoreOptionOnlyForFake() {
        #expect(LaunchOptions.tipStoreClient() == nil)
    }

    @Test func tipNoteShowsFromTenthWorkoutOnceOnly() {
        for count in [9, 10, 12] {
            #expect(TipNoteRules.shouldShow(savedNonDemoCount: count, alreadyShown: false) == (count >= 10))
            #expect(!TipNoteRules.shouldShow(savedNonDemoCount: count, alreadyShown: true))
        }
    }

    @Test func tipNoteSetsFlagOnShowOnly() throws {
        let defaults = try #require(UserDefaults(suiteName: "TipNoteTests.\(UUID())"))
        #expect(!TipNoteRules.markShownIfDue(savedNonDemoCount: 9, defaults: defaults))
        #expect(defaults.object(forKey: SyncedSettings.tipNoteShownKey) == nil)
        #expect(TipNoteRules.markShownIfDue(savedNonDemoCount: 10, defaults: defaults))
        #expect(defaults.bool(forKey: SyncedSettings.tipNoteShownKey))
        #expect(!TipNoteRules.markShownIfDue(savedNonDemoCount: 11, defaults: defaults))
    }

    @Test func tipNoteOptionOnlyWithArgument() {
        #expect(!LaunchOptions.tipNote)
    }
}
