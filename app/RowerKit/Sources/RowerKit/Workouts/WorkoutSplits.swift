public struct WorkoutSplit: Equatable, Sendable {
    public var index: Int
    /// 500 m, or the remainder for the last split.
    public var distance: Int
    public var time: Duration
    public var pace: Duration?
    public var averageSPM: Int?
    public var averageHR: Int?
}

public enum WorkoutSplits {
    /// Splits every `meters`; crossing times are interpolated linearly between samples.
    public static func splits(samples: [WorkoutSample], every meters: Int = 500) -> [WorkoutSplit] {
        guard meters > 0, let last = samples.last else { return [] }
        var result: [WorkoutSplit] = []
        var startDistance = 0
        var startTime = 0.0
        var nextIndex = 1
        var cursor = 0   // first sample not yet consumed by a split

        func crossingTime(_ target: Int) -> Double? {
            var prevT = 0.0, prevD = 0
            for s in samples {
                if s.distance >= target {
                    if s.distance == prevD { return Double(s.t) }
                    return prevT + (Double(s.t) - prevT) * Double(target - prevD) / Double(s.distance - prevD)
                }
                prevT = Double(s.t); prevD = s.distance
            }
            return nil
        }

        func append(endDistance: Int, endTime: Double) {
            var end = cursor
            while end < samples.count, samples[end].distance <= endDistance { end += 1 }
            if endDistance == last.distance { end = samples.count }
            let slice = samples[cursor..<max(cursor, end)]
            cursor = max(cursor, end)
            let dist = endDistance - startDistance
            let time = endTime - startTime
            result.append(WorkoutSplit(
                index: nextIndex, distance: dist, time: .seconds(time),
                pace: dist > 0 ? .seconds(time * 500 / Double(dist)) : nil,
                averageSPM: mean(activeSPM(slice)), averageHR: mean(slice.compactMap(\.hr))))
            nextIndex += 1
            startDistance = endDistance
            startTime = endTime
        }

        while startDistance + meters <= last.distance, let t = crossingTime(startDistance + meters) {
            append(endDistance: startDistance + meters, endTime: t)
        }
        if last.distance - startDistance >= 1 {
            append(endDistance: last.distance, endTime: Double(last.t))
        }
        return result
    }
}
