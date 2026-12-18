import Testing
@testable import Rower

/// Rower detection by advertised name (S09 C8: a cheap check, since every advertisement nearby arrives).
struct BLERowerRulesTests {
    @Test func cardiofitInAnyCaseAndPositionIsARower() {
        #expect(BLERower.isRowerName("Cardiofit"))
        #expect(BLERower.isRowerName("SportPlus CARDIOFIT R40"))
        #expect(BLERower.isRowerName("cardiofit-1234"))
    }

    @Test func otherNamesAndNoNameAreNotRowers() {
        #expect(!BLERower.isRowerName(nil))
        #expect(!BLERower.isRowerName(""))
        #expect(!BLERower.isRowerName("Polar H10 A1B2C3D4"))
        #expect(!BLERower.isRowerName("Cardio"))
    }
}
