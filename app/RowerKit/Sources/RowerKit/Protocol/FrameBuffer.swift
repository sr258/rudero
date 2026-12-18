/// Reassembles console notifications into frames. Handles frames split across
/// notifications, several frames in one notification and garbage in between.
public struct FrameBuffer: Sendable {
    private var pending: [UInt8] = []
    private var unknown: [UInt8] = []

    public init() {}

    /// Appends received bytes and returns all frames completed by them, in order.
    /// A partial frame at the end is kept for the next call.
    public mutating func append(_ bytes: some Sequence<UInt8>) -> [ReceivedFrame] {
        pending.append(contentsOf: bytes)
        var result: [ReceivedFrame] = []
        var index = 0

        parsing: while index < pending.count {
            let head = pending[index]
            let length: Int
            switch head {
            case 0x20: length = StatusMessage.length
            case 0x40: length = DeviceInfo.length
            default:
                unknown.append(head)
                index += 1
                continue parsing
            }
            guard pending.count - index >= length else { break parsing }  // wait for more
            let chunk = Array(pending[index..<(index + length)])
            if Self.isValid(chunk) {
                flushUnknown(into: &result)
                let frame: Frame = head == 0x20
                    ? .status(StatusMessage(bytes: chunk)!)
                    : .deviceInfo(DeviceInfo(bytes: chunk)!)
                result.append(ReceivedFrame(frame: frame, bytes: chunk))
                index += length
            } else {
                unknown.append(head)
                index += 1
            }
        }

        pending.removeFirst(index)
        flushUnknown(into: &result)
        return result
    }

    /// Drops any partial data (call on disconnect).
    public mutating func reset() {
        pending.removeAll()
        unknown.removeAll()
    }

    /// Checksum must match. For a status, distance and calories (bytes 4-7) must also be
    /// valid BCD: two back-to-back 6-byte `20 01 ...` frames can pass the 1-byte checksum by
    /// chance (it happens in the capture `cardiofit bluetooth received.csv`), and their bytes 4-5
    /// (`F2...FF`) are never BCD. Without this check such a pair yields a status with e.g.
    /// 2001 kcal that would corrupt the accumulated totals. Bytes 2-3 are not checked,
    /// because the protocol allows non-BCD markers there (`AA AE`).
    private static func isValid(_ chunk: [UInt8]) -> Bool {
        guard Checksum.compute(chunk.dropLast()) == chunk[chunk.count - 1] else { return false }
        guard chunk[0] == 0x20 else { return true }
        return BCD.decode(chunk[4], chunk[5]) != nil && BCD.decode(chunk[6], chunk[7]) != nil
    }

    private mutating func flushUnknown(into result: inout [ReceivedFrame]) {
        guard !unknown.isEmpty else { return }
        result.append(ReceivedFrame(frame: .unknown(unknown), bytes: unknown))
        unknown.removeAll()
    }
}
