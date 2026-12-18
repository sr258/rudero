import Foundation
import Testing
@testable import RowerKit

/// Feeds the recorded captures in `Fixtures/captures/` through the frame buffer.
struct CaptureTests {
    static let dataDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // RowerKitTests
        .appendingPathComponent("Fixtures/captures")

    static func bytes(fromHex hex: String) -> [UInt8] {
        var result: [UInt8] = []
        var index = hex.startIndex
        while let end = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex), end <= hex.endIndex, index < end {
            guard let byte = UInt8(hex[index..<end], radix: 16) else { return [] }
            result.append(byte)
            index = end
        }
        return result
    }

    /// Notifications in file order. `separator`/`quoted` describe the CSV dialect; the value is column 3.
    static func notifications(file: String, separator: Character, quoted: Bool) throws -> [[UInt8]] {
        let text = try String(contentsOf: dataDirectory.appendingPathComponent(file), encoding: .utf8)
        return text.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let columns = line.split(separator: separator, omittingEmptySubsequences: false)
            guard columns.count > 2 else { return nil }
            var value = String(columns[2])
            if quoted { value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            let bytes = bytes(fromHex: value)
            return bytes.isEmpty ? nil : bytes
        }
    }

    static func parse(_ notifications: [[UInt8]]) -> (statuses: Int, infos: Int, unknown: Int) {
        var buffer = FrameBuffer()
        var counts = (statuses: 0, infos: 0, unknown: 0)
        for n in notifications {
            for r in buffer.append(n) {
                switch r.frame {
                case .status: counts.statuses += 1
                case .deviceInfo: counts.infos += 1
                case .unknown: counts.unknown += 1
                }
            }
        }
        return counts
    }

    // A naive decoder reports 64 / 166 STATUS lines: it decodes each
    // notification on its own and ignores every row that is not exactly one 12-byte frame.
    // The buffer must find more. In "cardiofit bluetooth received.csv" there are 28 more:
    // 10 statuses merged with a 6-byte frame in one 18-byte notification, and 9 notifications
    // of 20 bytes (one status + the first 8 bytes of the next) completed by a 4-byte one (2 each).
    // A byte-stream scan by checksum alone finds 195: the extra one is a false positive made of
    // two consecutive 6-byte frames `20 01 29 02 B4 F9`, which the buffer must reject.
    static let decoderStatusCountAuswertung = 64
    static let decoderStatusCountBluetooth = 166
    static let expectedStatusCountAuswertung = 64
    static let expectedStatusCountBluetooth = 166 + 10 + 9 * 2
    static let expectedInfoCountBluetooth = 11

    @Test func auswertungRuderer() throws {
        let n = try Self.notifications(file: "auswertung ruderer.csv", separator: ";", quoted: false)
        let c = Self.parse(n)
        #expect(c.statuses >= Self.decoderStatusCountAuswertung)
        #expect(c.statuses == Self.expectedStatusCountAuswertung)
    }

    @Test func bluetoothReceived() throws {
        let n = try Self.notifications(file: "cardiofit bluetooth received.csv", separator: ",", quoted: true)
        let c = Self.parse(n)
        #expect(c.statuses >= Self.decoderStatusCountBluetooth)
        #expect(c.statuses == Self.expectedStatusCountBluetooth)
        #expect(c.infos == Self.expectedInfoCountBluetooth)
    }

    @Test func twoSixByteFramesWithMatchingChecksumAreNotAStatus() {
        var buffer = FrameBuffer()
        let short = Self.bytes(fromHex: "20012902b4f9")
        var frames = buffer.append(short)
        frames += buffer.append(short)
        frames += buffer.append(Self.bytes(fromHex: "203000000000000000000050"))
        let statuses = frames.compactMap { if case .status(let m) = $0.frame { m } else { nil } }
        #expect(statuses.count == 1)
        #expect(statuses.first?.strokeRate == 0)
        #expect(frames.filter { if case .unknown = $0.frame { true } else { false } }.flatMap(\.bytes) == short + short)
    }

    @Test func splitPairYieldsTwoStatuses() {
        var buffer = FrameBuffer()
        let first = Self.bytes(fromHex: "202000000000000000000040") + Self.bytes(fromHex: "2030000000000000")
        let second = Self.bytes(fromHex: "00000050")
        let a = buffer.append(first)
        let b = buffer.append(second)
        #expect(a.count == 1)
        #expect(b.count == 1)
        if case .status(let m) = b[0].frame { #expect(m.strokeRate == 0) } else { Issue.record("expected status") }
    }
}
