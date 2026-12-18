import RowerKit
import Testing
@testable import Rower

@MainActor struct WorkoutShortcutsTests {
    private let offer = LiveCooldown.offer(
        title: .targetReached, result: CooldownRulesTests.summary(), level: 5, bounds: 3...6, endLevel: 9)

    private func snap(_ phase: SessionPhase = .running, level: Int = 10, locked: Bool = false,
                      program: ProgramStatus? = nil) -> SessionSnapshot {
        SessionSnapshot(phase: phase, elapsed: .seconds(60), distanceMeters: 200, strokes: 30, calories: 10,
                        strokeRate: 24, heartRate: nil, pace: .seconds(125), level: level, target: nil,
                        targetProgress: nil, targetRemaining: nil, program: program, levelLocked: locked)
    }

    @Test func spaceRules() {
        #expect(WorkoutShortcuts.space(phase: .running, cooldown: nil, liveShown: true) == .pause)
        #expect(WorkoutShortcuts.space(phase: .paused(.user), cooldown: nil, liveShown: true) == .resume)
        #expect(WorkoutShortcuts.space(phase: .paused(.auto), cooldown: nil, liveShown: true) == .resume)
        #expect(WorkoutShortcuts.space(phase: .ready, cooldown: nil, liveShown: true) == nil)
        #expect(WorkoutShortcuts.space(phase: .ended(.user), cooldown: nil, liveShown: true) == nil)
        #expect(WorkoutShortcuts.space(phase: .running, cooldown: offer, liveShown: true) == nil)
        #expect(WorkoutShortcuts.space(phase: .running, cooldown: nil, liveShown: false) == nil)
        #expect(WorkoutShortcuts.space(phase: nil, cooldown: nil, liveShown: true) == nil)
    }

    private func can(_ delta: Int, _ snapshot: SessionSnapshot?, cooldown: LiveCooldown? = nil,
                     kind: RowerKind = .motorised, range: ClosedRange<Int> = 1...24,
                     shown: Bool = true) -> Bool {
        WorkoutShortcuts.canChangeLevel(by: delta, snapshot: snapshot, cooldown: cooldown, kind: kind,
                                        levelRange: range, liveShown: shown)
    }

    @Test func levelRange() {
        #expect(can(1, snap()) && can(-1, snap()))
        #expect(!can(1, snap(level: 24)) && can(-1, snap(level: 24)))
        #expect(can(1, snap(level: 1)) && !can(-1, snap(level: 1)))
        #expect(!can(1, snap(level: 10), range: 1...10))
    }

    @Test func noSessionOrNoLiveScreenOrEnded() {
        #expect(!can(1, nil))
        #expect(!can(1, snap(), shown: false))
        #expect(!can(1, snap(.ended(.user))))
    }

    @Test func raceLockDisablesBoth() {
        let s = snap(locked: true)
        #expect(!can(1, s) && !can(-1, s))
    }

    @Test func programBoundsWin() {
        let s = snap(program: ProgramStatus(levels: [5], segment: 0, remainingSeconds: 10, nextLevel: nil, secondsToNext: nil, canLevelDown: false, canLevelUp: true))
        #expect(can(1, s) && !can(-1, s))
    }

    @Test func cooldownBoundsAndManualRower() {
        let s = snap()
        // Offer level 5 within 3...6: up to 6, down to 4 allowed.
        #expect(can(1, s, cooldown: offer) && can(-1, s, cooldown: offer))
        let atTop = LiveCooldown.offer(title: .targetReached, result: CooldownRulesTests.summary(),
                                       level: 6, bounds: 3...6, endLevel: 9)
        #expect(!can(1, s, cooldown: atTop) && can(-1, s, cooldown: atTop))
        #expect(!can(1, s, cooldown: offer, kind: .manual))
    }

    @Test func manualRowerHasNoLevelKeys() {
        #expect(!can(1, snap(), kind: .manual) && !can(-1, snap(), kind: .manual))
    }

    @Test func levelOutsideReportedRangeCanStillMoveBack() {
        // e.g. level 20 kept from before the device info reported 1...16: − is allowed, + is not.
        #expect(can(-1, snap(level: 20), range: 1...16) && !can(1, snap(level: 20), range: 1...16))
    }
}

@MainActor struct WorkoutMenuStateTests {
    @Test func equalFlagsDifferentClosuresAreEqual() {
        var a = WorkoutMenuState(space: .pause, canLevelUp: true, canLevelDown: false)
        a.togglePause = {}
        var b = WorkoutMenuState(space: .pause, canLevelUp: true, canLevelDown: false)
        b.levelUp = { _ = 1 }
        #expect(a == b)
        #expect(a != WorkoutMenuState(space: .resume, canLevelUp: true, canLevelDown: false))
        #expect(a != WorkoutMenuState(space: .pause, canLevelUp: false, canLevelDown: false))
        #expect(a != WorkoutMenuState(space: .pause, canLevelUp: true, canLevelDown: true))
    }
}
