/// Situations the demo rower can simulate on demand (UC-04 AC5). Triggered from the debug
/// screen; the enum is not DEBUG-only so it can be tested.
public enum DemoScenario: CaseIterable, Sendable {
    /// No data for 9 s, then data again (watchdog shows *reconnecting* after 6 s).
    case connectionLoss
    /// Link down for 4 s, then up again with the console counters reset to 0. Within the
    /// 6 s grace, so the connection stays *connected* (S11c Decision 2).
    case disconnectAndReconnect
    /// Console counters jump to 0; the totals keep growing.
    case counterReset
    /// Rower heart rate 0 for 15 s.
    case heartRateLoss
    /// The next second also contains a frame with a bad checksum and 5 garbage bytes.
    case malformedFrames
    /// The next 5 statuses are split across two notifications at varying offsets.
    case splitFrames
    /// The next 5 seconds send status + device info (or, while running, two statuses) in one notification.
    case mergedFrames
    /// Next status: mode + level change + running (`0xC1`), console level = level + 3.
    case levelChangedAtConsole
    /// Next status reports the console as running (`0x81`).
    case consoleStart
    /// Next status reports the console as paused (`0x82`).
    case consolePause
    /// Reconnect, then the device info says manual rower (`0x56`).
    case manualRower
    /// Reconnect, then no device info is sent any more (fallback levels 1-24).
    case missingDeviceInfo
}
