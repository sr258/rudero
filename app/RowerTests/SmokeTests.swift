import Testing
import RowerKit

struct SmokeTests {
    @Test func appLinksRowerKit() {
        #expect(Checksum.compute([0x20, 0x01, 0x05, 0x00]) == 0x26)
    }
}
