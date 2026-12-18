import Testing
@testable import RowerKit

struct RowerLinkTests {
    static let info: [UInt8] = [0x40, 0x04, 0x52, 0x18, 0x01, 0x01, 0x01, 0x00, 0xB1]

    static func deviceInfo(units: UInt8 = 0x04, type: UInt8 = 0x52, max: UInt8 = 0x18, min: UInt8 = 0x01) -> [UInt8] {
        let body: [UInt8] = [0x40, units, type, max, min, 0x01, 0x01, 0x00]
        return body + [Checksum.compute(body)]
    }

    /// Stroke-rate variant (`20 30 ...`).
    static func rate(_ spm: UInt8, dist: UInt8 = 0, kcal: UInt8 = 0, hr: UInt8 = 0,
                     b9: UInt8 = 0, level: UInt8 = 0) -> [UInt8] {
        StatusMessageTests.bytes(flags: 0x30, b2: 0x00, b3: spm, b4: 0x00, b5: dist,
                                 b6: 0x00, b7: kcal, b8: hr, b9: b9, b10: level)
    }

    /// Stroke-count variant (`20 20 ...`).
    static func count(_ strokes: UInt8, dist: UInt8 = 0, kcal: UInt8 = 0, hr: UInt8 = 0,
                      b9: UInt8 = 0, level: UInt8 = 0) -> [UInt8] {
        StatusMessageTests.bytes(flags: 0x20, b2: 0x00, b3: strokes, b4: 0x00, b5: dist,
                                 b6: 0x00, b7: kcal, b8: hr, b9: b9, b10: level)
    }

    static func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

    // MARK: Reading

    @Test func mergesBothStatusVariants() throws {
        var link = RowerLink()
        link.receive(Self.rate(0x24, dist: 0x12, kcal: 0x05, hr: 120), at: .seconds(1))
        link.receive(Self.count(0x37, dist: 0x13, kcal: 0x06, hr: 121), at: .seconds(2))
        let r = try #require(link.reading)
        #expect(r.strokeRate == 24)
        #expect(r.strokeCount == 37)
        #expect(r.distanceMeters == 130)
        #expect(r.calories == 6)
        #expect(r.gripHeartRate == 121)
        #expect(r.receivedAt == .seconds(2))
        #expect(r.totals.distanceMeters == 130)
        #expect(r.totals.strokes == 37)
        #expect(r.totals == link.totals)
    }

    @Test func gripHeartRateZeroClearsValue() {
        var link = RowerLink()
        link.receive(Self.rate(0x24, hr: 120), at: .seconds(1))
        link.receive(Self.rate(0x24, hr: 0), at: .seconds(2))
        #expect(link.reading?.gripHeartRate == nil)
    }

    @Test func invalidBCDKeepsPreviousValue() {
        var link = RowerLink()
        link.receive(Self.rate(0x24), at: .seconds(1))
        link.receive(StatusMessageTests.bytes(flags: 0x30, b2: 0xAA, b3: 0xAE), at: .seconds(2))
        #expect(link.reading?.strokeRate == 24)
    }

    @Test func consoleFlagsAndLevel() {
        var link = RowerLink()
        link.receive(Self.rate(0x24, b9: 0xC1, level: 12), at: .seconds(1))
        #expect(link.reading?.consoleRunState == .running)
        #expect(link.reading?.levelChangedAtConsole == true)
        #expect(link.reading?.consoleLevel == 12)
        link.receive(Self.rate(0x24), at: .seconds(2))
        #expect(link.reading?.consoleRunState == nil)
        #expect(link.reading?.levelChangedAtConsole == false)
        #expect(link.reading?.consoleLevel == nil)
    }

    @Test func imperialDistanceIsConverted() {
        var link = RowerLink()
        link.receive(Self.deviceInfo(units: 0x02), at: .seconds(1))
        #expect(link.deviceInfo?.isMetric == false)
        // 0x10 BCD = 10 units of 0.01 mi = 160.9344 m -> 161
        link.receive(Self.rate(0x24, dist: 0x10), at: .seconds(2))
        #expect(link.reading?.distanceMeters == 161)
        #expect(link.totals.distanceMeters == 161)
    }

    @Test func counterResetKeepsTotals() {
        var link = RowerLink()
        link.receive(Self.count(0x50, dist: 0x40, kcal: 0x09), at: .seconds(1))
        link.resetConnection(at: .seconds(2))
        link.receive(Self.count(0x02, dist: 0x01, kcal: 0x01), at: .seconds(3))
        #expect(link.reading?.distanceMeters == 10)
        #expect(link.totals.distanceMeters == 410)
        #expect(link.totals.calories == 10)
        #expect(link.totals.strokes == 52)
    }

    @Test func resetTotals() {
        var link = RowerLink()
        link.receive(Self.count(0x50, dist: 0x40, kcal: 0x09), at: .seconds(1))
        link.resetTotals()
        #expect(link.totals.distanceMeters == 0 && link.totals.calories == 0 && link.totals.strokes == 0)
        #expect(link.reading?.totals == link.totals)
        #expect(link.reading?.strokeCount == 50)
        // Counting continues from the console's current values, not from 0.
        link.receive(Self.count(0x52, dist: 0x41, kcal: 0x09), at: .seconds(2))
        #expect(link.totals.distanceMeters == 10)
        #expect(link.totals.strokes == 2)
        #expect(link.totals.calories == 0)
        // A console reset after that still keeps the totals.
        link.receive(Self.count(0x01, dist: 0x01, kcal: 0x01), at: .seconds(3))
        #expect(link.totals.distanceMeters == 20)
        #expect(link.totals.strokes == 3)
        #expect(link.totals.calories == 1)
    }

    // MARK: Device info

    @Test func fallbackUntilDeviceInfo() {
        var link = RowerLink()
        #expect(link.deviceInfo == nil)
        #expect(link.effectiveInfo == .fallback)
        link.receive(Self.info, at: .seconds(1))
        #expect(link.deviceInfo == DeviceInfo(bytes: Self.info))
        #expect(link.effectiveInfo.levelRange == 1...24)
    }

    @Test func forgetDeviceKeepsTotals() {
        var link = RowerLink()
        link.receive(Self.deviceInfo(type: 0x56), at: .seconds(1))
        link.receive(Self.count(0x10, dist: 0x20, kcal: 0x03), at: .seconds(2))
        #expect(link.effectiveInfo.kind == .manual)
        let totals = link.totals
        link.forgetDevice(at: .seconds(3))
        #expect(link.deviceInfo == nil)
        #expect(link.reading == nil)
        #expect(link.effectiveInfo == .fallback)
        #expect(link.totals == totals)
        #expect(link.totals.distanceMeters == 200)
        // New readings continue the totals.
        link.receive(Self.count(0x01, dist: 0x01, kcal: 0x01), at: .seconds(4))
        #expect(link.reading?.totals.distanceMeters == 210)
    }

    @Test func resetConnectionKeepsInfoAndReadingButDropsPartialFrame() {
        var link = RowerLink()
        link.receive(Self.info, at: .seconds(1))
        link.receive(Self.rate(0x24), at: .seconds(1))
        let partial = Self.rate(0x25)
        link.receive(Array(partial[..<6]), at: .seconds(2))
        link.resetConnection(at: .seconds(3))
        #expect(link.deviceInfo != nil)
        #expect(link.reading?.strokeRate == 24)
        // The rest of the old partial frame is garbage now; the next full frame parses.
        link.receive(Array(partial[6...]) + Self.rate(0x26), at: .seconds(4))
        #expect(link.reading?.strokeRate == 26)
    }

    // MARK: Commands

    @Test func levelClampedToFallbackRange() {
        var link = RowerLink()
        #expect(link.nextCommand(for: DesiredState(runState: .running, level: 30), at: .zero).level == 24)
        #expect(link.nextCommand(for: DesiredState(runState: .running, level: 0), at: .zero).level == 1)
        #expect(link.nextCommand(for: DesiredState(runState: .running, level: 9), at: .zero).bytes
                == [0x20, 0x01, 0x09, 0x00, 0x2A])
    }

    @Test func levelClampedToDeviceRange() {
        var link = RowerLink()
        link.receive(Self.deviceInfo(max: 16, min: 2), at: .zero)
        #expect(link.nextCommand(for: DesiredState(runState: .running, level: 20), at: .zero).level == 16)
        #expect(link.nextCommand(for: DesiredState(runState: .running, level: 1), at: .zero).level == 2)
    }

    @Test func manualRowerSendsLevelZero() {
        var link = RowerLink()
        link.receive(Self.deviceInfo(type: 0x56), at: .zero)
        let command = link.nextCommand(for: DesiredState(runState: .running, level: 9), at: .zero)
        #expect(command.kind == .manual)
        #expect(command.bytes == [0x20, 0x01, 0x00, 0x00, 0x21])
    }

    @Test func defaultDesiredStateIsPausedLevel9() {
        var link = RowerLink()
        #expect(link.nextCommand(for: DesiredState(), at: .zero).bytes == [0x20, 0x02, 0x09, 0x00, 0x2B])
    }

    @Test func echoBitsSentOnceThenCleared() {
        var link = RowerLink()
        link.receive(Self.rate(0x24, b9: 0xC1, level: 12), at: .seconds(1))
        let first = link.nextCommand(for: DesiredState(runState: .running, level: 9), at: .seconds(1))
        #expect(first.echoMode && first.echoLevel)
        #expect(first.bytes == [0x20, 0xC1, 0x09, 0x00, 0xEA])
        let second = link.nextCommand(for: DesiredState(runState: .running, level: 9), at: .seconds(2))
        #expect(!second.echoMode && !second.echoLevel)
        #expect(link.lastCommand == second)
    }

    @Test func echoBitsAreKeptUntilTheNextCommand() {
        var link = RowerLink()
        link.receive(Self.rate(0x24, b9: 0x82), at: .seconds(1))
        let mode = link.nextCommand(for: DesiredState(), at: .seconds(1))
        #expect(mode.echoMode && !mode.echoLevel)
        // A flagged status followed by an unflagged one before the next command: still echoed.
        link.receive(Self.rate(0x24, b9: 0xC1), at: .seconds(2))
        link.receive(Self.rate(0x24, b9: 0x00), at: .seconds(2))
        let both = link.nextCommand(for: DesiredState(), at: .seconds(2))
        #expect(both.echoMode && both.echoLevel)
        link.receive(Self.rate(0x24, b9: 0x00), at: .seconds(3))
        let none = link.nextCommand(for: DesiredState(), at: .seconds(3))
        #expect(!none.echoMode && !none.echoLevel)
    }

    @Test func resetConnectionClearsEchoBits() {
        var link = RowerLink()
        link.receive(Self.rate(0x24, b9: 0xC1), at: .seconds(1))
        link.resetConnection(at: .seconds(2))
        let command = link.nextCommand(for: DesiredState(), at: .seconds(2))
        #expect(!command.echoMode && !command.echoLevel)
    }

    // MARK: Frame log

    @Test func frameLogNewestFirstWithCap() {
        var link = RowerLink()
        link.receive(Self.info, at: .seconds(1))
        _ = link.nextCommand(for: DesiredState(), at: .seconds(1))
        link.receive([0x01, 0x02], at: .seconds(2))
        #expect(link.frameLog.map(\.direction) == [.received, .sent, .received])
        #expect(link.frameLog[0].bytes == [0x01, 0x02])
        #expect(link.frameLog[1].hex == "20 02 09 00 2B")
        #expect(link.frameLog[2].bytes == Self.info)

        for i in 0..<(RowerLink.frameLogLimit + 10) {
            link.receive(Self.rate(0x24), at: .seconds(3 + i))
        }
        #expect(link.frameLog.count == RowerLink.frameLogLimit)
        #expect(link.frameLog[0].at == .seconds(3 + RowerLink.frameLogLimit + 9))
        #expect(Set(link.frameLog.map(\.id)).count == RowerLink.frameLogLimit)
    }

    // MARK: Liveness

    @Test func livenessThresholds() {
        var link = RowerLink()
        #expect(link.liveness(at: .seconds(100)) == .ok)  // no link started
        link.resetConnection(at: .zero)
        link.receive(Self.rate(0x24), at: .seconds(10))
        #expect(link.lastValidFrameAt == .seconds(10))
        // 6 s grace before *reconnecting*, link drop after 12 s (S11c Decision 1).
        #expect(link.liveness(at: .seconds(10) + Self.s(5.9)) == .ok)
        #expect(link.liveness(at: .seconds(16)) == .stale)
        #expect(link.liveness(at: .seconds(10) + Self.s(11.9)) == .stale)
        #expect(link.liveness(at: .seconds(22)) == .dead)
        // A valid frame brings it back.
        link.receive(Self.info, at: .seconds(23))
        #expect(link.liveness(at: .seconds(23)) == .ok)
    }

    @Test func livenessCountsFromLinkStartWithoutFrames() {
        var link = RowerLink()
        link.resetConnection(at: .seconds(5))
        #expect(link.liveness(at: .seconds(5) + Self.s(5.9)) == .ok)
        #expect(link.liveness(at: .seconds(11)) == .stale)
        #expect(link.liveness(at: .seconds(17)) == .dead)
        // A new link restarts the count even if an old frame is older.
        link.receive(Self.info, at: .seconds(18))
        link.resetConnection(at: .seconds(30))
        #expect(link.liveness(at: .seconds(31)) == .ok)
        #expect(link.liveness(at: .seconds(36)) == .stale)
    }

    @Test func publishedLivenessWithLinkUpIsTheWatchdog() {
        var link = RowerLink()
        link.resetConnection(at: .zero)
        link.receive(Self.rate(0x24), at: .seconds(10))
        for t in [10.0, 15.9, 16, 21.9, 22, 40] {
            #expect(link.publishedLiveness(linkUp: true, at: Self.s(t)) == link.liveness(at: Self.s(t)), "\(t)")
        }
    }

    /// A CoreBluetooth disconnect shows *reconnecting* only after the grace (S11c Decision 2).
    @Test func publishedLivenessWithLinkDownWaitsForTheGrace() {
        var link = RowerLink()
        link.resetConnection(at: .zero)
        link.receive(Self.rate(0x24), at: .seconds(10))
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(12)) == .ok)
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(10) + Self.s(5.9)) == .ok)
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(16)) == .stale)
        // Never `.dead` while down: there is no link to drop.
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(60)) == .stale)
        // Measured from the last valid frame, not from a later link start.
        link.resetConnection(at: .seconds(14))
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(16)) == .stale)
    }

    @Test func publishedLivenessWithLinkDownAndNoFrameIsStale() {
        var link = RowerLink()
        #expect(link.publishedLiveness(linkUp: false, at: .zero) == .stale)
        link.resetConnection(at: .seconds(5))
        link.receive([0x01, 0x02, 0x03], at: .seconds(6))  // not a valid frame
        #expect(link.publishedLiveness(linkUp: false, at: .seconds(7)) == .stale)
    }

    @Test func unknownBytesDoNotCountAsValidFrames() {
        var link = RowerLink()
        link.resetConnection(at: .zero)
        link.receive([0x01, 0x02, 0x03], at: .seconds(7))
        #expect(link.lastValidFrameAt == nil)
        #expect(link.liveness(at: .seconds(7)) == .stale)
        link.receive(Self.info, at: .seconds(8))
        #expect(link.liveness(at: .seconds(8)) == .ok)
    }

    // MARK: Device types

    @Test func signalStrengthFromRSSI() {
        #expect(SignalStrength(rssi: -40) == .strong)
        #expect(SignalStrength(rssi: -60) == .strong)
        #expect(SignalStrength(rssi: -61) == .medium)
        #expect(SignalStrength(rssi: -80) == .medium)
        #expect(SignalStrength(rssi: -81) == .weak)
        #expect(SignalStrength(rssi: 127) == .weak)
    }
}
