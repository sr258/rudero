import RowerKit
import Testing
@testable import Rower

struct RowerPageRulesTests {
    private let name = "Cardiofit 1234"

    @Test func connectedWithSameName() {
        #expect(RowerPageRules.status(connection: .connected(name: name), rememberedName: name) == .connected)
    }

    @Test func connectedToOtherRower() {
        #expect(RowerPageRules.status(connection: .connected(name: "Other"), rememberedName: name) == .notConnected)
    }

    @Test func connectingAndReconnecting() {
        #expect(RowerPageRules.status(connection: .connecting(name: name), rememberedName: name) == .connecting)
        #expect(RowerPageRules.status(connection: .reconnecting(name: name), rememberedName: name) == .connecting)
        #expect(RowerPageRules.status(connection: .connecting(name: "Other"), rememberedName: name) == .notConnected)
    }

    @Test func searchingAndBluetoothOff() {
        #expect(RowerPageRules.status(connection: .searching, rememberedName: name) == .notConnected)
        #expect(RowerPageRules.status(connection: .bluetoothOff, rememberedName: name) == .notConnected)
    }
}
