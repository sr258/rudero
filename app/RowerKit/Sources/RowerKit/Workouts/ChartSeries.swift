public enum ChartSeries {
    /// Averages buckets of consecutive samples down to at most `maxPoints`. Nil values are
    /// ignored per field; `t` and `distance` come from the bucket's last sample.
    public static func downsample(_ samples: [WorkoutSample], maxPoints: Int = 600) -> [WorkoutSample] {
        guard maxPoints > 0, samples.count > maxPoints else { return samples }
        let size = (samples.count + maxPoints - 1) / maxPoints
        return stride(from: 0, to: samples.count, by: size).map { start in
            let bucket = samples[start..<min(start + size, samples.count)]
            let last = bucket.last!
            let paces = bucket.compactMap(\.pace)
            return WorkoutSample(
                t: last.t, distance: last.distance, strokes: last.strokes, calories: last.calories,
                spm: mean(bucket.compactMap(\.spm)), hr: mean(bucket.compactMap(\.hr)),
                level: mean(bucket.compactMap(\.level)),
                pace: paces.isEmpty ? nil : paces.reduce(0, +) / Double(paces.count))
        }
    }

    public struct Point: Equatable, Sendable {
        public var t: Int
        public var distance: Int
        public var value: Double
    }

    /// Splits the samples into contiguous runs where `value` is not nil, so a chart can draw
    /// each run as its own line and does not bridge gaps (pace at the start and after pauses).
    public static func runs(_ samples: [WorkoutSample], value: (WorkoutSample) -> Double?) -> [[Point]] {
        var result: [[Point]] = []
        var current: [Point] = []
        for s in samples {
            if let v = value(s) {
                current.append(Point(t: s.t, distance: s.distance, value: v))
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
