import Foundation
import RowerKit

/// Everything the live screen shows, as a plain value so previews and the gallery need no device.
@MainActor struct LiveModel {
    var snapshot: SessionSnapshot
    /// When the snapshot arrived: time based bars run on from it, at most 1.5 s (S09c Decision 19).
    var snapshotReceivedAt = Date.now
    /// The connection is not `.connected` while the session exists (UC-02 AC1).
    var connectionLost = false
    var kind: RowerKind = .motorised
    var levelRange: ClosedRange<Int> = 1...24
    var isDemo = false
    /// Zone 1...5 of the current heart rate; `nil` below zone 1 or without HRmax (UC-21).
    var heartRateZone: Int?
    var heartRateSource: HeartRateSource?
    var hero: LiveMetric = .distance
    /// The three secondary metrics of the compact layout (T3).
    var compactSecondary: [LiveMetric] = [.time, .pace, .heartRate]
    /// Race against a ghost (UC-14); `nil` without one.
    var ghost: GhostStatus?
    /// "Target reached" offer or running cooldown (UC-08 AC8); `nil` while rowing. Ghost lane,
    /// progress and announcements are off while it is set.
    var cooldown: LiveCooldown?
    var onStart: () -> Void = {}
    var onPause: () -> Void = {}
    var onResume: () -> Void = {}
    var onEnd: () -> Void = {}
    var onCancel: () -> Void = {}
    var onLevelDown: () -> Void = {}
    var onLevelUp: () -> Void = {}
    /// "Cool down" on the offer (UC-08 AC8).
    var onCoolDown: () -> Void = {}
    /// "Finish" on the offer or during the cooldown: shows the summary.
    var onFinish: () -> Void = {}
    var onSetHero: (LiveMetric) -> Void = { _ in }
    var onSetCompactSecondary: (Int, LiveMetric) -> Void = { _, _ in }

    /// Current interval phase (UC-10 AC3); `nil` for other sessions.
    var interval: IntervalStatus? { snapshot.interval }
    /// Current program segment (UC-11 AC4); `nil` for other sessions.
    var program: ProgramStatus? { snapshot.program }
    /// The level follows the race reference and − / + are disabled (UC-14 AC5).
    var levelLocked: Bool { snapshot.levelLocked }
    /// During a program − / + stop at the offset bound (UC-07 AC5), otherwise at the level range;
    /// never during a locked race.
    /// With a cooldown, − / + stay within the cooldown bounds (Decision 4) and a manual rower
    /// has no level row (Decision 6).
    var canLevelDown: Bool { Self.canChangeLevel(by: -1, snapshot: snapshot, cooldown: cooldown, kind: kind, levelRange: levelRange) }
    var canLevelUp: Bool { Self.canChangeLevel(by: 1, snapshot: snapshot, cooldown: cooldown, kind: kind, levelRange: levelRange) }

    /// The rule behind the − / + buttons and the Workout menu's Level Up / Down (S11 T1).
    static func canChangeLevel(by delta: Int, snapshot: SessionSnapshot, cooldown: LiveCooldown?,
                               kind: RowerKind, levelRange: ClosedRange<Int>) -> Bool {
        if let cooldown { return cooldown.canChangeLevel(by: delta, kind: kind) }
        // A manual rower has no − / + on the live screen (Decision 6), so the menu has none either.
        if kind == .manual || snapshot.levelLocked { return false }
        if let program = snapshot.program { return delta < 0 ? program.canLevelDown : program.canLevelUp }
        return delta < 0 ? snapshot.level > levelRange.lowerBound : snapshot.level < levelRange.upperBound
    }
}

/// The live screen after "Target reached" (UC-08 AC8, S09e Decision 13).
enum LiveCooldown: Equatable, Sendable {
    /// "Target reached" / "Workout complete" with the frozen result, the cooldown level that
    /// Cool down would start with and the level the workout ended on (target line).
    case offer(title: CooldownTitle, result: WorkoutSummary, level: Int, bounds: ClosedRange<Int>, endLevel: Int)
    /// The running cooldown (also while waiting for the first stroke: `snapshot.phase == .ready`).
    case active(snapshot: SessionSnapshot, bounds: ClosedRange<Int>)

    var level: Int {
        switch self {
        case .offer(_, _, let level, _, _): level
        case .active(let snapshot, _): snapshot.level
        }
    }

    var bounds: ClosedRange<Int> {
        switch self {
        case .offer(_, _, _, let bounds, _), .active(_, let bounds): bounds
        }
    }

    /// Whether the level row is shown: never for a manual rower (Decision 6).
    static func showsLevel(kind: RowerKind) -> Bool { kind != .manual }

    /// − / + within the cooldown bounds; never on a manual rower.
    func canChangeLevel(by delta: Int, kind: RowerKind) -> Bool {
        Self.showsLevel(kind: kind) && bounds.contains(level + delta)
    }
}

/// Lead and boat positions of a race against a ghost (UC-14 AC1).
struct GhostStatus: Equatable {
    /// Metres the user is ahead (positive) or behind (negative).
    var lead: Int
    /// Positions on the lane, 0...1.
    var ownFraction: Double
    var ghostFraction: Double
    /// Metres rowed by the ghost at this moment.
    var ghostMeters = 0
}
