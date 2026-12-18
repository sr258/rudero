/// A parsed notification frame from the console.
public enum Frame: Equatable, Sendable {
    case status(StatusMessage)
    case deviceInfo(DeviceInfo)
    /// Bytes that do not form a valid frame (garbage, short frames, bad checksum).
    case unknown([UInt8])
}

/// A frame together with the raw bytes it was parsed from (for the debug log).
public struct ReceivedFrame: Equatable, Sendable {
    public let frame: Frame
    public let bytes: [UInt8]

    public init(frame: Frame, bytes: [UInt8]) {
        self.frame = frame
        self.bytes = bytes
    }
}
