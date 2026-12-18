/// Command `0x20` (app to console), 5 bytes: `20 <ctrl> <P1> 00 <checksum>`.
public struct RowerCommand: Equatable, Sendable {
    public var runState: RunState
    public var level: Int
    public var kind: RowerKind
    /// Echo of the console's mode flag (status byte 9 bit 7).
    public var echoMode: Bool
    /// Echo of the console's level-changed flag (status byte 9 bit 6).
    public var echoLevel: Bool

    public init(runState: RunState, level: Int, kind: RowerKind = .motorised,
                echoMode: Bool = false, echoLevel: Bool = false) {
        self.runState = runState
        self.level = level
        self.kind = kind
        self.echoMode = echoMode
        self.echoLevel = echoLevel
    }

    public var bytes: [UInt8] {
        var control: UInt8 = 0
        if echoMode { control |= 0x80 }
        if echoLevel { control |= 0x40 }
        switch runState {
        case .running: control |= 0x01
        case .paused: control |= 0x02
        case .stopped: break
        }
        let p1: UInt8 = (kind == .manual || runState == .stopped)
            ? 0 : UInt8(clamping: max(level, 0))
        let body: [UInt8] = [0x20, control, p1, 0x00]
        return body + [Checksum.compute(body)]
    }
}
