/// The machine type a Cardiofit console reports in its device info (byte 2, UC-01 AC4).
/// The same console family drives rowers, bikes, ellipticals, steppers and treadmills; the
/// app supports the two rower types only (S11 Decision 4, I-38).
public enum CardiofitMachine: Equatable, Hashable, Sendable {
    case rower, manualRower, treadmill, bike, elliptical, stepper, manualBike, manualElliptical
    case unknown(UInt8)

    public init(typeCode: UInt8) {
        switch typeCode {
        case 0x52: self = .rower
        case 0x56: self = .manualRower
        case 0x64: self = .treadmill
        case 0x78: self = .bike
        case 0x8C: self = .elliptical
        case 0xA0: self = .stepper
        case 0x96: self = .manualBike
        case 0x86: self = .manualElliptical
        default: self = .unknown(typeCode)
        }
    }

    /// The type code this machine reports.
    public var typeCode: UInt8 {
        switch self {
        case .rower: 0x52
        case .manualRower: 0x56
        case .treadmill: 0x64
        case .bike: 0x78
        case .elliptical: 0x8C
        case .stepper: 0xA0
        case .manualBike: 0x96
        case .manualElliptical: 0x86
        case .unknown(let code): code
        }
    }

    /// Only rowers are driven; any other machine is disconnected before a further command.
    public var isSupported: Bool {
        switch self {
        case .rower, .manualRower: true
        default: false
        }
    }
}
