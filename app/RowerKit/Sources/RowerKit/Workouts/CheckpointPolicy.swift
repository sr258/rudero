/// When a running workout is written to the store (UC-16 AC3): at the first opportunity,
/// every 10 s of session time, and whenever a pause starts.
public enum CheckpointPolicy {
    public static let interval: Duration = .seconds(10)

    /// - Parameters:
    ///   - now: monotonic time of the caller's clock.
    ///   - last: time of the last checkpoint; `nil` when none was written yet.
    ///   - enteredPause: the session went from not paused to paused with this update.
    public static func isDue(now: Duration, last: Duration?, enteredPause: Bool) -> Bool {
        guard let last else { return true }
        return enteredPause || now - last >= interval
    }
}
