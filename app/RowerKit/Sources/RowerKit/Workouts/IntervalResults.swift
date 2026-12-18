/// Result of one work phase of an interval workout (UC-10 AC5, UC-18 AC2).
public struct PhaseResult: Equatable, Sendable {
    /// Repetition, 1-based.
    public var number: Int
    public var seconds: Int
    public var meters: Int
    /// 500 × seconds / meters; `nil` at 0 m.
    public var averagePace: Duration?
    public var averageSPM: Int?
    public var averageHR: Int?
}

public enum IntervalResults {
    /// Work phases (even phase indices) from the samples' `phase`. The recorder stamps the sample
    /// at a boundary second with the new phase (the engine switches at exactly the boundary), so a
    /// phase lasts from its first sample (0 for the very first) to the first sample of the next
    /// phase, or to its own last sample at the end. Samples without `phase` give an empty result.
    public static func workPhases(samples: [WorkoutSample]) -> [PhaseResult] {
        var result: [PhaseResult] = []
        var start = 0
        while start < samples.count {
            guard let phase = samples[start].phase else { start += 1; continue }
            var end = start
            while end + 1 < samples.count, samples[end + 1].phase == phase { end += 1 }
            defer { start = end + 1 }
            guard phase % 2 == 0 else { continue }
            let slice = samples[start...end]
            let first = start > 0 ? samples[start] : nil
            let last = end + 1 < samples.count ? samples[end + 1] : samples[end]
            let seconds = last.t - (first?.t ?? 0)
            let meters = last.distance - (first?.distance ?? 0)
            result.append(PhaseResult(
                number: phase / 2 + 1, seconds: seconds, meters: meters,
                averagePace: meters > 0 ? .seconds(Double(seconds) * 500 / Double(meters)) : nil,
                averageSPM: mean(activeSPM(slice)), averageHR: mean(slice.compactMap(\.hr))))
        }
        return result
    }
}
