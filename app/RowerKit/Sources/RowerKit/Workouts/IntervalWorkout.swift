import Foundation

/// Length of one interval phase (UC-10 AC1): a time or a distance.
public enum PhaseLength: Codable, Hashable, Sendable {
    case time(seconds: Int)
    case distance(meters: Int)
}

/// One work or rest phase of an interval workout (UC-10 AC1).
public struct IntervalPhase: Codable, Hashable, Sendable {
    public var length: PhaseLength
    /// Level set when the phase starts (1…24, clamped to the device range); `nil` keeps the
    /// current level.
    public var level: Int?
    /// Stroke rate for the pacer (14…40, S08); no other effect.
    public var strokeRate: Int?

    public init(length: PhaseLength, level: Int? = nil, strokeRate: Int? = nil) {
        self.length = length
        self.level = level
        self.strokeRate = strokeRate
    }
}

/// One entry of the flattened phase list: work, rest, work, …, work.
public struct PlannedPhase: Hashable, Sendable {
    /// Position in `IntervalWorkout.phases`; even indices are work phases.
    public var index: Int
    public var isWork: Bool
    /// 1-based repetition the phase belongs to.
    public var repetition: Int
    public var phase: IntervalPhase

    public init(index: Int, isWork: Bool, repetition: Int, phase: IntervalPhase) {
        self.index = index
        self.isWork = isWork
        self.repetition = repetition
        self.phase = phase
    }
}

/// An interval workout (UC-10): `repetitions` × work, with a rest between two work phases.
public struct IntervalWorkout: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// User-given name; "" means the structure is used as the name (formatted in the app).
    public var name: String
    public var repetitions: Int
    public var work: IntervalPhase
    public var rest: IntervalPhase

    public static let repetitionRange = 1...50
    public static let workSeconds = 10...3600
    public static let restSeconds = 5...1800
    public static let secondsStep = 5
    public static let workMeters = 100...10_000
    public static let restMeters = 50...5_000
    public static let metersStep = 50
    public static let levelRange = 1...24
    public static let strokeRateRange = 14...40

    public init(id: UUID = UUID(), name: String = "", repetitions: Int,
                work: IntervalPhase, rest: IntervalPhase) {
        self.id = id
        self.name = name
        self.repetitions = repetitions
        self.work = work
        self.rest = rest
    }

    /// Work, rest, work, …, work: 2 × repetitions − 1 entries (no rest after the last work).
    public var phases: [PlannedPhase] {
        let count = max(1, repetitions)
        return (0..<(2 * count - 1)).map { index in
            let isWork = index.isMultiple(of: 2)
            return PlannedPhase(index: index, isWork: isWork, repetition: index / 2 + 1,
                                phase: isWork ? work : rest)
        }
    }

    /// Built-in presets (UC-10 AC2), without levels or stroke rates.
    public static let presets: [IntervalWorkout] = [
        preset("00000000-0000-0000-0001-000000000001", 8, .time(seconds: 60), .time(seconds: 60)),
        preset("00000000-0000-0000-0001-000000000002", 10, .time(seconds: 30), .time(seconds: 30)),
        preset("00000000-0000-0000-0001-000000000003", 4, .time(seconds: 240), .time(seconds: 180)),
        preset("00000000-0000-0000-0001-000000000004", 6, .distance(meters: 500), .time(seconds: 90)),
        preset("00000000-0000-0000-0001-000000000005", 3, .distance(meters: 2_000), .time(seconds: 300)),
    ]

    private static func preset(_ id: String, _ repetitions: Int, _ work: PhaseLength,
                               _ rest: PhaseLength) -> IntervalWorkout {
        IntervalWorkout(id: UUID(uuidString: id)!, repetitions: repetitions,
                        work: IntervalPhase(length: work), rest: IntervalPhase(length: rest))
    }
}

/// Live state of an interval workout (UC-10 AC3, AC4).
public struct IntervalStatus: Equatable, Sendable {
    public var phaseIndex: Int
    public var isWork: Bool
    /// 1-based repetition of the current phase.
    public var repetition: Int
    public var repetitions: Int
    /// Time phase: remaining whole seconds, rounded up like the time target.
    public var remainingSeconds: Int?
    /// Distance phase: remaining meters.
    public var remainingMeters: Int?
    /// Progress of the current phase, 0…1.
    public var progress: Double
    /// The following phase; `nil` in the last work phase.
    public var next: PlannedPhase?
    /// 3, 2, 1 in the last 3 s of a timed rest phase, else `nil`.
    public var countdown: Int?
    /// Pacer stroke rate of the current phase (S08).
    public var strokeRate: Int?

    public init(phaseIndex: Int, isWork: Bool, repetition: Int, repetitions: Int,
                remainingSeconds: Int?, remainingMeters: Int?, progress: Double,
                next: PlannedPhase?, countdown: Int?, strokeRate: Int?) {
        self.phaseIndex = phaseIndex
        self.isWork = isWork
        self.repetition = repetition
        self.repetitions = repetitions
        self.remainingSeconds = remainingSeconds
        self.remainingMeters = remainingMeters
        self.progress = progress
        self.next = next
        self.countdown = countdown
        self.strokeRate = strokeRate
    }
}
