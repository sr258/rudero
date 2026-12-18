import Testing
@testable import RowerKit

struct StatusMessageTests {
    /// Builds a status from bytes 1...10 and appends the checksum.
    static func bytes(flags: UInt8, b2: UInt8 = 0, b3: UInt8 = 0, b4: UInt8 = 0, b5: UInt8 = 0,
                      b6: UInt8 = 0, b7: UInt8 = 0, b8: UInt8 = 0, b9: UInt8 = 0, b10: UInt8 = 0) -> [UInt8] {
        let body: [UInt8] = [0x20, flags, b2, b3, b4, b5, b6, b7, b8, b9, b10]
        return body + [Checksum.compute(body)]
    }

    @Test func strokeRateVariant() throws {
        let s = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b2: 0x00, b3: 0x24, b4: 0x01, b5: 0x23, b6: 0x00, b7: 0x45, b8: 120)))
        #expect(s.strokeRate == 24)
        #expect(s.strokeCount == nil)
        #expect(s.distanceUnits == 123)
        #expect(s.calories == 45)
        #expect(s.gripHeartRate == 120)
    }

    @Test func strokeCountVariant() throws {
        let s = try #require(StatusMessage(bytes: Self.bytes(flags: 0x20, b2: 0x01, b3: 0x05)))
        #expect(s.strokeRate == nil)
        #expect(s.strokeCount == 105)
        #expect(s.gripHeartRate == nil)
    }

    @Test func invalidBCDOnlyAffectsThatField() throws {
        let s = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b2: 0xAA, b3: 0xAE, b4: 0x00, b5: 0x10)))
        #expect(s.strokeRate == nil)
        #expect(s.distanceUnits == 10)
    }

    @Test func byte9Combinations() throws {
        let none = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0x00)))
        #expect(!none.modeFlag && !none.levelChangedAtConsole && none.consoleRunState == nil)

        let start = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0x81)))
        #expect(start.modeFlag && !start.levelChangedAtConsole && start.consoleRunState == .running)

        let pause = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0x82)))
        #expect(pause.modeFlag && pause.consoleRunState == .paused)

        let level = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0xC1)))
        #expect(level.modeFlag && level.levelChangedAtConsole && level.consoleRunState == .running)

        let stop = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0x80)))
        #expect(stop.consoleRunState == .stopped)

        let invalid = try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b9: 0x83)))
        #expect(invalid.modeFlag && invalid.consoleRunState == nil)
    }

    @Test func consoleLevel() throws {
        #expect(try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b10: 12))).consoleLevel == 12)
        #expect(try #require(StatusMessage(bytes: Self.bytes(flags: 0x30, b10: 0))).consoleLevel == nil)
    }

    @Test func wrongLengthRejected() {
        #expect(StatusMessage(bytes: [0x20, 0x01]) == nil)
    }
}
