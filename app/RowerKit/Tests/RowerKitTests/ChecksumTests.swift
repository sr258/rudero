import Testing
@testable import RowerKit

struct ChecksumTests {
    @Test func emptyInputIsZero() {
        #expect(Checksum.compute([UInt8]()) == 0)
    }

    @Test(arguments: [1, 12, 24])
    func levelCommand(level: UInt8) {
        #expect(Checksum.compute([0x20, 0x01, level, 0x00]) == level &+ 0x21)
    }

    @Test func overflowWraps() {
        #expect(Checksum.compute([0xFF, 0x02]) == 0x01)
    }

    @Test func recordedIdleFrame() {
        let frame: [UInt8] = [0x40, 0x04, 0x52, 0x18, 0x01, 0x01, 0x01, 0x00, 0xB1]
        #expect(Checksum.compute(frame.dropLast()) == 0xB1)
        #expect(Checksum.compute(frame.prefix(8)) == frame[8])
    }
}
