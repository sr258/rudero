/// Where the shown stroke rate comes from (UC-09 AC4). The raw values are the stored setting.
public enum StrokeRateSource: String, CaseIterable, Sendable {
    /// Calculated by the app from the stroke count over the last 30 s (default).
    case strokeCount
    /// The console's own value, averaged over 20 s (mean of the stroke durations).
    case consoleSmoothed
}
