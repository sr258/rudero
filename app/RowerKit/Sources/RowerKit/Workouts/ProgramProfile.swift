/// Geometry of a program profile chart (S06 C2 K3): the 20 segment levels as a continuous
/// stepped outline, split at the current position into a done and a remaining part.
public enum ProgramProfile {
    public struct Point: Equatable, Sendable {
        /// Position in segments, 0…`levels.count`.
        public var x: Double
        public var level: Int

        public init(x: Double, level: Int) {
            self.x = x
            self.level = level
        }
    }

    /// Corner points of the stepped profile between `from` and `to` (in segments, clamped to
    /// 0…`levels.count`): each segment contributes its start and end at its level, so a linear
    /// line or area through the points has vertical steps and no gaps. Empty when the range has
    /// no length.
    public static func outline(levels: [Int], from: Double = 0, to: Double? = nil) -> [Point] {
        let count = Double(levels.count)
        let lo = min(max(from, 0), count)
        let hi = min(max(to ?? count, lo), count)
        guard hi > lo else { return [] }
        var points: [Point] = []
        for (index, level) in levels.enumerated() {
            let start = max(Double(index), lo)
            let end = min(Double(index + 1), hi)
            guard end > start else { continue }
            for point in [Point(x: start, level: level), Point(x: end, level: level)] where points.last != point {
                points.append(point)
            }
        }
        return points
    }
}

extension ProgramProfile {
    /// The profile as rowed (summary and detail): each segment with recorded levels shows the
    /// last level recorded in it, so the in-session offset and device ranges above 24 are
    /// included; segments not reached keep the planned shape shifted by the last offset. The
    /// planned levels use 1…max(24, peak), since the device range is not stored with a workout.
    public static func rowedLevels(program: ResistanceProgram, run: ProgramRun,
                                   samples: [WorkoutSample]) -> [Int] {
        let planned = program.levels(peak: run.peakLevel, range: 1...max(24, run.peakLevel))
        var rowed: [Int?] = Array(repeating: nil, count: planned.count)
        for sample in samples {
            guard let level = sample.level else { continue }
            rowed[run.segment(atSeconds: sample.t)] = level
        }
        guard let last = rowed.lastIndex(where: { $0 != nil }), let lastLevel = rowed[last] else { return planned }
        let offset = lastLevel - planned[last]
        return planned.indices.map { rowed[$0] ?? max(1, planned[$0] + offset) }
    }
}

extension ProgramRun {
    /// Position in segments (0…20) after `seconds` of workout time, e.g. 9.5 in the middle of
    /// the tenth segment.
    public func position(elapsedSeconds seconds: Double) -> Double {
        let segment = Double(max(segmentSeconds, 1))
        return min(max(seconds / segment, 0), Double(ResistanceProgram.segmentCount))
    }
}
