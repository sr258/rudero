import Testing
@testable import RowerKit

struct RowerCommandTests {
    @Test func documentedExamples() {
        #expect(RowerCommand(runState: .running, level: 9).bytes == [0x20, 0x01, 0x09, 0x00, 0x2A])
        #expect(RowerCommand(runState: .paused, level: 9).bytes == [0x20, 0x02, 0x09, 0x00, 0x2B])
        #expect(RowerCommand(runState: .stopped, level: 9).bytes == [0x20, 0x00, 0x00, 0x00, 0x20])
    }

    @Test func echoBits() {
        let both = RowerCommand(runState: .running, level: 9, echoMode: true, echoLevel: true)
        #expect(both.bytes == [0x20, 0xC1, 0x09, 0x00, 0xEA])
        let mode = RowerCommand(runState: .paused, level: 9, echoMode: true)
        #expect(mode.bytes[1] == 0x82)
        let level = RowerCommand(runState: .paused, level: 9, echoLevel: true)
        #expect(level.bytes[1] == 0x42)
    }

    @Test func manualRowerSendsLevelZero() {
        let cmd = RowerCommand(runState: .running, level: 9, kind: .manual)
        #expect(cmd.bytes == [0x20, 0x01, 0x00, 0x00, 0x21])
    }

    @Test func checksumIsSumOfBytes() {
        for level in 1...24 {
            let b = RowerCommand(runState: .running, level: level).bytes
            #expect(b[4] == UInt8(level + 0x21))
        }
    }
}
