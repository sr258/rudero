public enum RowerKind: Sendable, Equatable {
    case motorised, manual
}

/// Device info `0x40` (console to app), 9 bytes.
public struct DeviceInfo: Equatable, Sendable {
    public static let length = 9

    public var isMetric: Bool
    public var kind: RowerKind
    /// Raw type code (byte 2).
    public var typeCode: UInt8
    public var levelRange: ClosedRange<Int>

    /// The machine the console belongs to; only rowers are supported (UC-01 AC4).
    public var machine: CardiofitMachine { CardiofitMachine(typeCode: typeCode) }

    public init(isMetric: Bool, kind: RowerKind, typeCode: UInt8, levelRange: ClosedRange<Int>) {
        self.isMetric = isMetric
        self.kind = kind
        self.typeCode = typeCode
        self.levelRange = levelRange
    }

    /// Used whenever no device info has arrived: metric, motorised, levels 1-24.
    public static let fallback = DeviceInfo(
        isMetric: true, kind: .motorised, typeCode: 0x52, levelRange: 1...24)

    /// Parses a 9-byte device info. Does not verify the checksum.
    public init?(bytes: [UInt8]) {
        guard bytes.count == Self.length, bytes[0] == 0x40 else { return nil }
        isMetric = bytes[1] == 0x04
        typeCode = bytes[2]
        kind = typeCode == 0x56 ? .manual : .motorised
        let maxLevel = Int(bytes[3])
        let minLevel = Int(bytes[4])
        if minLevel >= 1, maxLevel >= minLevel {
            levelRange = minLevel...maxLevel
        } else {
            levelRange = Self.fallback.levelRange
        }
    }
}
