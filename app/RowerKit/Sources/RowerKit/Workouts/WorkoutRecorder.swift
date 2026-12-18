/// Records one sample per workout second (UC-16). Elapsed time only advances while running,
/// so pauses produce neither samples nor gaps.
public struct WorkoutRecorder: Sendable, Equatable {
    public private(set) var samples: [WorkoutSample] = []

    public init() {}

    /// Appends samples up to `t` when the whole elapsed seconds exceed the last recorded `t`.
    public mutating func record(_ snapshot: SessionSnapshot, kind: RowerKind) {
        let t = Self.seconds(snapshot.elapsed)
        guard t > (samples.last?.t ?? 0) else { return }
        fill(upTo: t, snapshot, kind)
    }

    /// Appends samples up to the final second when the last one is not at it.
    public mutating func finish(_ snapshot: SessionSnapshot, kind: RowerKind) {
        let t = Self.seconds(snapshot.elapsed)
        guard t > 0, t != samples.last?.t else { return }
        fill(upTo: t, snapshot, kind)
    }

    /// Drops the samples after second `t` (a cooldown that ended by the 10 s rule at the last
    /// stroke does not keep the idle seconds).
    public mutating func trim(toSecond t: Int) {
        samples.removeAll { $0.t > t }
    }

    /// One sample per whole second: skipped seconds get the current values (I-05).
    private mutating func fill(upTo t: Int, _ snapshot: SessionSnapshot, _ kind: RowerKind) {
        var next = (samples.last?.t ?? 0) + 1
        while next <= t {
            samples.append(Self.sample(t: next, snapshot, kind))
            next += 1
        }
    }

    private static func seconds(_ d: Duration) -> Int {
        Int(d.components.seconds)
    }

    private static func sample(t: Int, _ s: SessionSnapshot, _ kind: RowerKind) -> WorkoutSample {
        let pace = s.pace.map { Double($0.components.seconds) + Double($0.components.attoseconds) / 1e18 }
        return WorkoutSample(t: t, distance: s.distanceMeters, strokes: s.strokes, calories: s.calories,
                             spm: s.strokeRate, hr: s.heartRate,
                             level: kind == .manual ? nil : s.level, pace: pace,
                             phase: s.interval?.phaseIndex,
                             hrSource: s.heartRate == nil ? nil : s.heartRateSource,
                             spmConsole: s.consoleStrokeRate, spmCount: s.countStrokeRate,
                             caloriesEstimate: s.estimatedCalories)
    }
}
