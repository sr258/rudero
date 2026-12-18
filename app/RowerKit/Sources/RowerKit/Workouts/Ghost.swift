import Foundation

/// An opponent that rows a fixed course next to the user (UC-14).
public struct Ghost: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// An earlier workout: its samples, its duration and its final distance.
        case reference(samples: [WorkoutSample], finishSeconds: Double, finalDistance: Int)
        /// A constant pace in seconds per 500 m.
        case fixedPace(secondsPer500: Int)
    }

    public var source: Source
    /// The reference workout's resistance levels, replayed during a race (UC-14 AC5); `nil` for a
    /// fixed pace and for a reference without levels.
    public var levelSchedule: RaceLevelSchedule?

    public init(source: Source) {
        self.source = source
    }

    /// A ghost from an earlier workout. Without decodable samples (bulk-seeded data) it rows at
    /// the workout's average pace instead; `nil` when the workout has no pace (Decision 16).
    public init?(reference summary: WorkoutSummary, samples: [WorkoutSample]) {
        if samples.isEmpty {
            guard let pace = summary.averagePace else { return nil }
            let seconds = Double(pace.components.seconds) + Double(pace.components.attoseconds) / 1e18
            self.init(source: .fixedPace(secondsPer500: max(1, Int(seconds.rounded()))))
        } else {
            self.init(source: .reference(samples: samples.sorted { $0.t < $1.t },
                                         finishSeconds: summary.elapsed.totalSeconds,
                                         finalDistance: summary.distanceMeters))
            levelSchedule = RaceLevelSchedule(reference: samples)
        }
    }

    /// Distance in metres after `seconds` of workout time.
    public func distance(at seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        switch source {
        case .fixedPace(let pace):
            return seconds * 500 / Double(max(pace, 1))
        case .reference(let samples, _, _):
            guard let last = samples.last else { return 0 }
            if seconds >= Double(last.t) { return Double(last.distance) }
            var previousT = 0.0
            var previousDistance = 0.0
            for sample in samples {
                let t = Double(sample.t)
                if seconds <= t {
                    guard t > previousT else { return Double(sample.distance) }
                    let fraction = (seconds - previousT) / (t - previousT)
                    return previousDistance + fraction * (Double(sample.distance) - previousDistance)
                }
                previousT = t
                previousDistance = Double(sample.distance)
            }
            return Double(last.distance)
        }
    }

    /// Metres the user is ahead (positive) or behind (negative), rounded.
    public func lead(ownDistance: Int, at seconds: Double) -> Int {
        Int((Double(ownDistance) - distance(at: seconds)).rounded())
    }

    /// Length of the lane the two boats race on: the target distance, or what the ghost covers
    /// in a time target; never shorter than the user's distance.
    public func laneLength(target: SessionTarget?, ownDistance: Int) -> Double {
        var length = Double(ownDistance)
        switch target {
        case .distance(let meters): length = max(length, Double(meters))
        case .time(let seconds): length = max(length, distance(at: Double(seconds)))
        default: break
        }
        return length
    }

    /// Time the ghost needs for `distance` metres (the result of a distance target).
    public func finishSeconds(distance: Int) -> Double {
        switch source {
        case .reference(_, let finishSeconds, _): finishSeconds
        case .fixedPace(let pace): Double(distance) / 500 * Double(pace)
        }
    }
}

public extension Duration {
    var totalSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// Which earlier workouts can serve as a ghost (UC-14 AC3).
public enum GhostReferences {
    /// Saved, reached, time or distance target, with a distance and a pace; newest first.
    public static func candidates(_ summaries: [WorkoutSummary]) -> [WorkoutSummary] {
        summaries.filter { summary in
            guard summary.targetReached, summary.distanceMeters > 0, summary.averagePace != nil else { return false }
            switch summary.target {
            case .time, .distance: return true
            default: return false
            }
        }
        .sorted { $0.startDate > $1.startDate }
    }

    /// One best per distinct target and level of the time and distance candidates, in the order of
    /// `BestKey.areInIncreasingOrder`. A workout id missing from `levels` has level `nil`.
    public static func bests(in summaries: [WorkoutSummary],
                             levels: [UUID: Int]) -> [(key: BestKey, best: WorkoutSummary)] {
        var groups: [BestKey: WorkoutSummary] = [:]
        for summary in candidates(summaries).sorted(by: { $0.startDate < $1.startDate }) {
            guard let target = summary.target else { continue }
            let key = BestKey(target: target, level: levels[summary.id])
            if let current = groups[key], !key.isBetter(summary, than: current) { continue }
            groups[key] = summary
        }
        return groups.keys.sorted(by: BestKey.areInIncreasingOrder).map { ($0, groups[$0]!) }
    }
}

/// How an ended workout compares with its ghost (UC-14 AC4).
public enum GhostResult: Equatable, Sendable {
    public enum Measure: Equatable, Sendable {
        case seconds(Double)
        case meters(Int)
    }

    case beaten(by: Measure)
    case behind(by: Measure)
    case level
    case notFinished

    public static func make(summary: WorkoutSummary, ghost: Ghost) -> GhostResult {
        guard summary.targetReached else { return .notFinished }
        switch summary.target {
        case .distance(let meters):
            // The target distance, not the summary's (it overshoots by the last packet's metres).
            let difference = ((ghost.finishSeconds(distance: meters)
                               - summary.elapsed.totalSeconds) * 10).rounded() / 10
            if abs(difference) < 0.05 { return .level }
            return difference > 0 ? .beaten(by: .seconds(difference)) : .behind(by: .seconds(-difference))
        case .time(let seconds):
            let difference = summary.distanceMeters - Int(ghost.distance(at: Double(seconds)).rounded())
            if difference == 0 { return .level }
            return difference > 0 ? .beaten(by: .meters(difference)) : .behind(by: .meters(-difference))
        default:
            return .notFinished
        }
    }
}
