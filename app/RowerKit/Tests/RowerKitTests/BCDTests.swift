import Testing
@testable import RowerKit

struct BCDTests {
    @Test func decodesFourDigits() {
        #expect(BCD.decode(0x01, 0x23) == 123)
        #expect(BCD.decode(0x99, 0x99) == 9999)
        #expect(BCD.decode(0x00, 0x00) == 0)
    }

    @Test func invalidNibbleGivesNil() {
        #expect(BCD.decode(0xAA, 0xAE) == nil)
        #expect(BCD.decode(0x01, 0x2A) == nil)
        #expect(BCD.decode(0x0F, 0x00) == nil)
    }
}
