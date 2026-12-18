import Foundation
import RowerKit

/// What the Picture in Picture window shows (UC-29 AC1, S11 Decision 12): a pure value built from
/// the session, so the rules are unit tested and the view only draws. No AVKit; compiles on both
/// platforms.
struct PiPContent: Equatable {
    /// A labelled value; label and unit come from the metric (`unitKey` follows the calorie source).
    struct Value: Equatable {
        var metric: LiveMetric
        var text: String
        var isEstimate = false
        /// Heart rate zone (1...5) of a heart rate value; `nil` for other metrics and without zones.
        var zone: Int?
    }

    enum Mode: Equatable {
        /// Rowing.
        case live
        /// Ready or paused, any reason: the phase text on top, the rest dimmed.
        case paused(SessionPhase)
        /// "Target reached" / "Workout complete": title, hero and a hint (the `hero` is the frozen result).
        case finished(CooldownTitle)
        /// The running cooldown (UC-08 AC8).
        case cooldown
    }

    var mode: Mode
    var hero: Value
    /// The three values of the compact layout (the cooldown shows time, distance, strokes and heart rate as hero + 3).
    var secondary: [Value]
    /// Bar for a target, interval or ghost; `nil` for Just row, a program (drawn as `program`), the cooldown.
    var progress: PiPProgress?
    var program: PiPProgram?
    /// The level bar; `nil` on a manual rower and in `.finished`.
    var level: PiPLevel?

    @MainActor static func make(snapshot: SessionSnapshot, hero: LiveMetric, secondary: [LiveMetric],
                                cooldown: LiveCooldown?, ghost: GhostStatus?, deviceInfo: DeviceInfo,
                                heartRateZone: Int? = nil) -> PiPContent {
        let showsLevel = LiveCooldown.showsLevel(kind: deviceInfo.kind)

        func value(_ metric: LiveMetric) -> Value {
            Value(metric: metric, text: metric.value(in: snapshot), isEstimate: snapshot.shownCalories.isEstimate,
                  zone: metric == .heartRate && snapshot.heartRate != nil ? heartRateZone : nil)
        }

        switch cooldown {
        case .offer(let title, let result, _, _, _):
            let metric = CooldownSectionRules.hero(for: result.target)
            return PiPContent(
                mode: .finished(title),
                hero: Value(metric: metric, text: CooldownSectionRules.heroValue(metric, result: result)),
                secondary: [], progress: nil, program: nil, level: nil)
        case .active(let active, _):
            return PiPContent(
                mode: .cooldown,
                hero: value(.time),
                secondary: [LiveMetric.distance, .strokes, .heartRate].map(value),
                progress: nil, program: nil,
                level: showsLevel ? PiPLevel(current: active.level, range: deviceInfo.levelRange) : nil)
        case nil:
            break
        }

        let mode: Mode
        switch snapshot.phase {
        case .ready, .paused: mode = .paused(snapshot.phase)
        case .running, .ended: mode = .live
        }
        var content = PiPContent(
            mode: mode, hero: value(hero),
            secondary: LiveMetric.compactSlots(hero: hero, selection: secondary).map(value),
            progress: nil, program: nil,
            level: showsLevel ? PiPLevel(current: snapshot.level, range: deviceInfo.levelRange) : nil)
        if let interval = snapshot.interval {
            content.progress = intervalProgress(interval)
        } else if let status = snapshot.program {
            content.program = programProgress(status, snapshot: snapshot, levelRange: deviceInfo.levelRange)
        } else if let ghost {
            content.progress = ghostProgress(ghost, snapshot: snapshot)
        } else if snapshot.target != nil {
            content.progress = targetProgress(snapshot)
        }
        return content
    }

    // MARK: Progress

    @MainActor private static func targetProgress(_ snapshot: SessionSnapshot) -> PiPProgress {
        let left = TargetBars.remainingValue(snapshot).map { String(localized: "\($0) left") }
        return PiPProgress(fraction: clamp(snapshot.targetProgress ?? 0), leading: "", trailing: left, tint: .normal)
    }

    /// "Work 3/8" and "0:42 left" (a distance phase "180 m left").
    @MainActor private static func intervalProgress(_ status: IntervalStatus) -> PiPProgress {
        let phase = status.isWork ? String(localized: "Work") : String(localized: "Rest")
        let remaining = status.remainingSeconds == nil
            ? TargetBars.metersText(status.remainingMeters ?? 0) : IntervalProgressView.remainingText(status)
        return PiPProgress(fraction: clamp(status.progress),
                           leading: "\(phase) \(IntervalProgressView.repetitionText(status))",
                           trailing: String(localized: "\(remaining) left"),
                           tint: status.isWork ? .intervalWork : .intervalRest)
    }

    /// The target on the left, "+12 m ahead" (green) or "−8 m behind" (red) on the right.
    @MainActor private static func ghostProgress(_ ghost: GhostStatus, snapshot: SessionSnapshot) -> PiPProgress {
        let lead = GhostLaneView.leadText(ghost.lead)
        let text: String
        let tint: PiPTint
        if ghost.lead > 0 {
            text = String(localized: "\(lead) m ahead"); tint = .ahead
        } else if ghost.lead < 0 {
            text = String(localized: "\(lead) m behind"); tint = .behind
        } else {
            text = String(localized: "\(lead) m"); tint = .normal
        }
        return PiPProgress(fraction: clamp(ghost.ownFraction), leading: targetText(snapshot.target), trailing: text,
                           tint: tint)
    }

    private static func targetText(_ target: SessionTarget?) -> String {
        switch target {
        case .time(let seconds): LiveMetric.formatTime(.seconds(seconds))
        case .distance(let meters): TargetBars.metersText(meters)
        case .calories(let kcal): String(localized: "\(LiveMetric.formatCount(kcal)) kcal")
        case .strokes(let count): String(localized: "\(LiveMetric.formatCount(count)) strokes")
        default: ""
        }
    }

    @MainActor private static func programProgress(_ status: ProgramStatus, snapshot: SessionSnapshot,
                                                   levelRange: ClosedRange<Int>) -> PiPProgram {
        var position = 0.0
        if case .program(let run) = snapshot.target {
            position = run.position(elapsedSeconds: snapshot.elapsed / .seconds(1))
        }
        return PiPProgram(levels: status.levels, range: levelRange, position: position,
                          text: ProgramProgressView.compactText(status, levelRange: levelRange))
    }

    private static func clamp(_ fraction: Double) -> Double { min(max(fraction, 0), 1) }
}

/// Bar of the PiP window: fill, text inside at the left and right.
struct PiPProgress: Equatable {
    var fraction: Double
    var leading: String
    var trailing: String?
    var tint: PiPTint
}

enum PiPTint: Equatable {
    case normal, ahead, behind, intervalWork, intervalRest
}

/// The program profile instead of a bar: levels, done part up to `position` (segments, 0…20) and the
/// text "Level 5 → 7 in 0:23 · 7:53 left".
struct PiPProgram: Equatable {
    var levels: [Int]
    var range: ClosedRange<Int>
    var position: Double
    var text: String
}

/// The vertical level bar: the current level on the device's range.
struct PiPLevel: Equatable {
    var current: Int
    var range: ClosedRange<Int>

    /// 0 at the lowest level, 1 at the highest.
    var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max(Double(current - range.lowerBound) / Double(span), 0), 1)
    }

    /// Height of the pointer label (the level number and the arrow).
    static let pointerHeight: CGFloat = 16

    /// Centre of the pointer from the top of a track of `trackHeight` (lowest level at the bottom),
    /// clamped so the whole label stays inside the track's frame at the lowest and highest level.
    func pointerCenterY(trackHeight: CGFloat) -> CGFloat {
        let half = Self.pointerHeight / 2
        guard trackHeight > Self.pointerHeight else { return trackHeight / 2 }
        return min(max(trackHeight * (1 - fraction), half), trackHeight - half)
    }
}
