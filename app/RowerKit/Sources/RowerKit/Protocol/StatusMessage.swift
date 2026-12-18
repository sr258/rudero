/// Run state of the console or requested by the app.
public enum RunState: Sendable, Equatable {
    case stopped, paused, running
}

/// Status message `0x20` (console to app), 12 bytes.
public struct StatusMessage: Equatable, Sendable {
    public static let length = 12

    public var flags: UInt8
    /// Strokes per minute (only in the variant with flag bit 4 set).
    public var strokeRate: Int?
    /// Console stroke counter (only in the variant with flag bit 4 clear).
    public var strokeCount: Int?
    /// Distance in 10 m (metric) or 0.01 mi (imperial); conversion happens later.
    public var distanceUnits: Int?
    public var calories: Int?
    /// Heart rate from the console's grip sensors; `nil` if 0.
    public var gripHeartRate: Int?
    /// Only set when `modeFlag` is true.
    public var consoleRunState: RunState?
    /// Byte 9 bit 7: the console reports its run state.
    public var modeFlag: Bool
    /// Byte 9 bit 6: the level is being changed at the console.
    public var levelChangedAtConsole: Bool
    /// Level of the console (byte 10); `nil` if 0.
    public var consoleLevel: Int?

    /// Parses a 12-byte status message. Does not verify the checksum.
    public init?(bytes: [UInt8]) {
        guard bytes.count == Self.length, bytes[0] == 0x20 else { return nil }
        flags = bytes[1]
        let value = BCD.decode(bytes[2], bytes[3])
        if flags & 0x10 != 0 {
            strokeRate = value
            strokeCount = nil
        } else {
            strokeRate = nil
            strokeCount = value
        }
        distanceUnits = BCD.decode(bytes[4], bytes[5])
        calories = BCD.decode(bytes[6], bytes[7])
        gripHeartRate = bytes[8] == 0 ? nil : Int(bytes[8])
        modeFlag = bytes[9] & 0x80 != 0
        levelChangedAtConsole = bytes[9] & 0x40 != 0
        if modeFlag {
            switch bytes[9] & 0x03 {
            case 0b01: consoleRunState = .running
            case 0b10: consoleRunState = .paused
            case 0b00: consoleRunState = .stopped
            default: consoleRunState = nil
            }
        } else {
            consoleRunState = nil
        }
        consoleLevel = bytes[10] == 0 ? nil : Int(bytes[10])
    }
}
