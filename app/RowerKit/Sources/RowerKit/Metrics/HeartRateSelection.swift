public enum HeartRateSource: Equatable, Sendable {
    /// A BLE heart rate strap connected to the app.
    case strap
    /// Relayed by the rower's console: hand grips or a chest strap paired with the console.
    case rower
}

public enum HeartRateSelection {
    /// The strap wins when it delivers a value, else the rower's value (UC-03 AC3).
    public static func select(strap: Int?, rower: Int?) -> (bpm: Int, source: HeartRateSource)? {
        if let strap, strap > 0 { return (strap, .strap) }
        if let rower, rower > 0 { return (rower, .rower) }
        return nil
    }
}
