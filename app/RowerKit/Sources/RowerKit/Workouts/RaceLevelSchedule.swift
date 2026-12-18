/// The resistance levels of a reference workout by workout second; a race against it replays
/// them (UC-14 AC5, Decision 12).
public struct RaceLevelSchedule: Equatable, Sendable {
    private struct Step: Equatable, Sendable {
        let t: Int
        let level: Int
    }

    /// Samples with a level, by workout second ascending.
    private let steps: [Step]

    /// `nil` when no sample has a level (manual rower).
    public init?(reference samples: [WorkoutSample]) {
        let steps = samples.compactMap { sample in sample.level.map { Step(t: sample.t, level: $0) } }
            .sorted { $0.t < $1.t }
        guard !steps.isEmpty else { return nil }
        self.steps = steps
    }

    /// Level of the last sample at or before `second`; before the first sample the first level,
    /// after the end the last.
    public func level(atSecond second: Int) -> Int {
        steps.last { $0.t <= second }?.level ?? steps[0].level
    }
}
