import Testing
@testable import RowerKit

struct FrameBufferTests {
    static let status = StatusMessageTests.bytes(flags: 0x30, b2: 0x00, b3: 0x24, b4: 0x00, b5: 0x10, b8: 100)
    static let info: [UInt8] = [0x40, 0x04, 0x52, 0x18, 0x01, 0x01, 0x01, 0x00, 0xB1]

    static func frames(_ r: [ReceivedFrame]) -> [Frame] { r.map(\.frame) }

    @Test func singleStatusAndInfo() {
        var buffer = FrameBuffer()
        let s = buffer.append(Self.status)
        #expect(s.count == 1)
        guard case .status(let m) = s[0].frame else { Issue.record("not status"); return }
        #expect(m.strokeRate == 24)
        #expect(s[0].bytes == Self.status)
        let i = buffer.append(Self.info)
        #expect(Self.frames(i) == [.deviceInfo(DeviceInfo(bytes: Self.info)!)])
    }

    @Test func splitAtEveryOffset() {
        for offset in 1..<Self.status.count {
            var buffer = FrameBuffer()
            let first = buffer.append(Self.status[..<offset])
            #expect(first.isEmpty, "offset \(offset)")
            let second = buffer.append(Self.status[offset...])
            #expect(second.count == 1, "offset \(offset)")
            #expect(second.first?.bytes == Self.status)
        }
    }

    @Test func mergedFrames() {
        var buffer = FrameBuffer()
        let r = buffer.append(Self.status + Self.info + Self.status)
        #expect(r.count == 3)
        #expect(r.map(\.bytes) == [Self.status, Self.info, Self.status])
    }

    @Test func garbageBeforeAndBetween() {
        var buffer = FrameBuffer()
        let r = buffer.append([0x01, 0x02] + Self.status + [0xFF, 0xEE, 0xDD] + Self.info)
        #expect(r.count == 4)
        #expect(r[0].frame == .unknown([0x01, 0x02]))
        if case .status = r[1].frame {} else { Issue.record("expected status") }
        #expect(r[2].frame == .unknown([0xFF, 0xEE, 0xDD]))
        if case .deviceInfo = r[3].frame {} else { Issue.record("expected info") }
    }

    @Test func badChecksumIsUnknownAndNextFrameStillParses() {
        var bad = Self.status
        bad[11] &+= 1
        var buffer = FrameBuffer()
        let r = buffer.append(bad + Self.info)
        #expect(r.count == 2)
        #expect(r[0].frame == .unknown(bad))
        if case .deviceInfo = r[1].frame {} else { Issue.record("expected info") }
    }

    @Test func sixByteFramesAreUnknown() {
        var buffer = FrameBuffer()
        let short: [UInt8] = [0x20, 0x01, 0x05, 0x02, 0x24, 0xF9]
        var all = buffer.append(short)
        all += buffer.append(Self.status)
        let unknown = all.filter { if case .unknown = $0.frame { true } else { false } }
        let statuses = all.filter { if case .status = $0.frame { true } else { false } }
        #expect(statuses.count == 1)
        #expect(unknown.flatMap(\.bytes) == short)
    }

    @Test func resetDropsPartialFrame() {
        var buffer = FrameBuffer()
        _ = buffer.append(Self.status[..<5])
        buffer.reset()
        let r = buffer.append(Self.status)
        #expect(r.count == 1)
        if case .status = r[0].frame {} else { Issue.record("expected status") }
    }
}
