/// The resistance level a workout counts under for personal bests (UC-19, Decision 1).
public enum WorkoutLevel {
    /// The level with the most samples (one sample is one second of workout time); a tie goes to
    /// the higher level. Samples without a level are ignored; `nil` when no sample has one.
    public static func dominant(_ samples: [WorkoutSample]) -> Int? {
        var counts: [Int: Int] = [:]
        for case let level? in samples.map(\.level) { counts[level, default: 0] += 1 }
        return counts.max { a, b in a.value != b.value ? a.value < b.value : a.key < b.key }?.key
    }
}
