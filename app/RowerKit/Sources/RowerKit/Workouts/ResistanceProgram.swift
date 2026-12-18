import Foundation

/// One of the classic resistance programs (UC-11): 20 equally long segments whose values are
/// only a shape, scaled to the chosen highest level.
public struct ResistanceProgram: Hashable, Sendable, Identifiable {
    public let id: Int
    public let key: String
    /// English name; also the String Catalog key.
    public let nameEN: String
    /// 20 profile values; only their ratio to the maximum matters.
    public let values: [Int]

    public static let segmentCount = 20
    public static let minutesRange = 10...99
    /// Default duration while no program has been started yet (shared memory, S06 C1 K2).
    public static let defaultMinutes = 15

    public init(id: Int, key: String, nameEN: String, values: [Int]) {
        self.id = id
        self.key = key
        self.nameEN = nameEN
        self.values = values
    }

    /// Segment levels (without offset) for the highest level `peak`: the share of each value of
    /// the program's own maximum, rounded, never below the range's lower bound. `peak` is
    /// clamped to `range` first, so the highest segment equals the clamped peak.
    public func levels(peak: Int, range: ClosedRange<Int>) -> [Int] {
        let peak = min(max(peak, range.lowerBound), range.upperBound)
        let top = Double(values.max() ?? 1)
        return values.map { value in
            let scaled = (Double(peak) * Double(value) / top).rounded(.toNearestOrAwayFromZero)
            return max(range.lowerBound, Int(scaled))
        }
    }

    /// Default highest level: the middle of the device range (12 on 1…24, 8 on 1…16).
    public static func defaultPeak(range: ClosedRange<Int>) -> Int {
        (range.lowerBound + range.upperBound) / 2
    }

    /// Offsets that keep the whole profile inside `range`; always contains 0.
    public func offsetRange(levels: [Int], range: ClosedRange<Int>) -> ClosedRange<Int> {
        (range.lowerBound - (levels.min() ?? range.lowerBound))
            ... (range.upperBound - (levels.max() ?? range.upperBound))
    }

    public static let classic: [ResistanceProgram] = [
        ResistanceProgram(id: 0, key: "pro_0", nameEN: "Rising tide",
                          values: [1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8, 8, 9, 10, 10, 11, 11]),
        ResistanceProgram(id: 1, key: "pro_1", nameEN: "Tide turn",
                          values: [4, 5, 5, 6, 6, 7, 7, 8, 9, 10, 10, 9, 8, 7, 7, 6, 6, 5, 5, 4]),
        ResistanceProgram(id: 2, key: "pro_2", nameEN: "Swell",
                          values: [5, 6, 7, 8, 10, 10, 8, 7, 6, 6, 7, 8, 10, 10, 8, 7, 6, 6, 7, 8]),
        ResistanceProgram(id: 3, key: "pro_3", nameEN: "Choppy water",
                          values: [1, 2, 4, 5, 4, 2, 1, 2, 4, 5, 4, 2, 1, 2, 4, 5, 6, 5, 3, 1]),
        ResistanceProgram(id: 4, key: "pro_4", nameEN: "Slack water",
                          values: [10, 10, 9, 8, 7, 6, 5, 4, 3, 2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10]),
        ResistanceProgram(id: 5, key: "pro_5", nameEN: "Headwind",
                          values: [2, 2, 3, 4, 5, 6, 7, 8, 8, 8, 8, 8, 8, 7, 6, 5, 4, 3, 2, 2]),
        ResistanceProgram(id: 6, key: "pro_6", nameEN: "Pyramid",
                          values: [4, 4, 5, 6, 7, 8, 9, 10, 11, 12, 12, 11, 10, 9, 8, 7, 6, 5, 4, 4]),
        ResistanceProgram(id: 7, key: "pro_7", nameEN: "Rapids",
                          values: [4, 4, 5, 6, 10, 10, 4, 4, 5, 6, 10, 10, 4, 4, 5, 6, 10, 10, 4, 4]),
        ResistanceProgram(id: 8, key: "pro_8", nameEN: "Upstream",
                          values: [4, 4, 5, 6, 8, 10, 12, 12, 12, 12, 12, 12, 12, 12, 10, 8, 6, 5, 4, 4]),
        ResistanceProgram(id: 9, key: "pro_9", nameEN: "Power pieces",
                          values: [1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15, 1, 1, 15, 15]),
    ]
}

/// A chosen program run (UC-11 AC2, AC3): program, duration and highest level. The in-session
/// offset lives only in the engine.
public struct ProgramRun: Codable, Hashable, Sendable {
    public var programID: Int
    public var minutes: Int
    public var peakLevel: Int

    public init(programID: Int, minutes: Int, peakLevel: Int) {
        self.programID = programID
        self.minutes = minutes
        self.peakLevel = peakLevel
    }

    /// Length of one of the 20 segments: minutes × 60 / 20.
    public var segmentSeconds: Int { minutes * 3 }
    public var totalSeconds: Int { minutes * 60 }

    /// Segment at a workout time (whole seconds), 0…19.
    public func segment(atSeconds seconds: Int) -> Int {
        min(ResistanceProgram.segmentCount - 1, max(0, seconds) / max(segmentSeconds, 1))
    }
}

/// Live state of a resistance program (UC-11 AC4).
public struct ProgramStatus: Equatable, Sendable {
    /// The 20 segment levels including the offset.
    public var levels: [Int]
    public var segment: Int
    /// Remaining seconds of the whole program, rounded up.
    public var remainingSeconds: Int
    /// The next **different** level (runs of equal levels across segments count together);
    /// `nil` in the last run, where the next event is the end of the program.
    public var nextLevel: Int?
    /// Seconds until `nextLevel` starts; `nil` in the last run.
    public var secondsToNext: Int?
    public var canLevelDown: Bool
    public var canLevelUp: Bool

    public init(levels: [Int], segment: Int, remainingSeconds: Int, nextLevel: Int?,
                secondsToNext: Int?, canLevelDown: Bool, canLevelUp: Bool) {
        self.levels = levels
        self.segment = segment
        self.remainingSeconds = remainingSeconds
        self.nextLevel = nextLevel
        self.secondsToNext = secondsToNext
        self.canLevelDown = canLevelDown
        self.canLevelUp = canLevelUp
    }

    /// First segment after `segment` whose level differs from the level at `segment`, with that
    /// level; `nil` when the level stays the same until the end (the last run).
    public static func nextChange(levels: [Int], after segment: Int) -> (segment: Int, level: Int)? {
        guard levels.indices.contains(segment) else { return nil }
        let current = levels[segment]
        guard let index = levels.indices.first(where: { $0 > segment && levels[$0] != current }) else {
            return nil
        }
        return (index, levels[index])
    }
}
