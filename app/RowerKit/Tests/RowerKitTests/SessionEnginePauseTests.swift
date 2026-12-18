import Testing
@testable import RowerKit

/// Counters dropped during a pause (UC-08 AC7).
private struct Console {
    var counters = CounterAccumulator()
    var distance = 0
    var calories = 0
    var strokes = 0
    var runState: RunState?

    mutating func reading() -> RowerReading {
        counters.add(distanceMeters: distance, calories: calories, strokeCount: strokes)
        return RowerReading(strokeRate: 24, strokeCount: strokes, distanceMeters: distance,
                            calories: calories, gripHeartRate: 120, consoleRunState: runState,
                            totals: counters)
    }

    /// One stroke: +1 stroke, +10 m, +1 kcal.
    mutating func stroke() -> RowerReading {
        strokes += 1
        distance += 10
        calories += 1
        return reading()
    }
}

private func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

private func makeEngine(_ console: inout Console, autoPause: Bool = true) -> SessionEngine {
    SessionEngine(target: nil, level: 9, levelRange: 1...24, kind: .motorised,
                  autoPause: autoPause, reading: console.reading(), at: .zero)
}

extension SessionEngine {
    fileprivate mutating func feed(_ reading: RowerReading?, connected: Bool = true, at: Duration) {
        update(reading: reading, connected: connected, levelRange: levelRange, kind: kind, at: at)
    }
    fileprivate func shown(at: Duration) -> (distance: Int, calories: Int, strokes: Int) {
        let snapshot = snapshot(at: at)
        return (snapshot.distanceMeters, snapshot.calories, snapshot.strokes)
    }
}

struct SessionEnginePauseTests {
    /// Engine running with 3 strokes (30 m, 3 kcal) at 3 s.
    private func running(_ console: inout Console, autoPause: Bool = true) -> SessionEngine {
        var engine = makeEngine(&console, autoPause: autoPause)
        for t in 1...3 { engine.feed(console.stroke(), at: s(Double(t))) }
        return engine
    }

    @Test func strokeAfterGraceResumesAndCountsOneStep() {
        var console = Console()
        var engine = running(&console)
        engine.pause(at: s(4))
        // 2 s later: inside the grace window, counts, no resume.
        engine.feed(console.stroke(), at: s(6))
        #expect(engine.phase == .paused(.user))
        #expect(engine.shown(at: s(6)) == (40, 4, 4))
        // After the grace window the stroke resumes and counts with its distance and calories.
        engine.feed(console.stroke(), at: s(8))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(8)) == (50, 5, 5))
    }

    @Test func distanceWithoutStrokeAfterGraceIsDropped() {
        var console = Console()
        var engine = running(&console)
        engine.pause(at: s(4))
        console.distance += 7
        console.calories += 1
        engine.feed(console.reading(), at: s(10))
        #expect(engine.phase == .paused(.user))
        #expect(engine.shown(at: s(10)) == (30, 3, 3))
    }

    @Test func gracePeriodCountsWithoutResuming() {
        var console = Console()
        var engine = running(&console)
        engine.pause(at: s(4))
        console.distance += 5
        engine.feed(console.reading(), at: s(5))
        engine.feed(console.stroke(), at: s(6.9))
        #expect(engine.phase == .paused(.user))
        #expect(engine.shown(at: s(7)) == (45, 4, 4))
    }

    @Test func resumeTapAndIncreaseOnSameReadingCounts() {
        var console = Console()
        var engine = running(&console)
        engine.pause(at: s(4))
        engine.resume(at: s(10))
        engine.feed(console.stroke(), at: s(10))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(10)) == (40, 4, 4))
    }

    @Test func autoPauseResumedByStrokeCountsOnlyTheResumingIncrease() {
        var console = Console()
        var engine = running(&console)
        // No stroke for 10 s: auto-pause. Distance creeps without a stroke.
        console.distance += 3
        engine.feed(console.reading(), at: s(14))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.shown(at: s(14)) == (30, 3, 3))
        engine.feed(console.stroke(), at: s(20))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(20)) == (40, 4, 4))
    }

    @Test func consolePauseDropsEverythingUntilResume() {
        var console = Console()
        var engine = running(&console)
        console.runState = .paused
        engine.feed(console.reading(), at: s(4))
        #expect(engine.phase == .paused(.console))
        // The I-04 case: 28 strokes, 140 m, 5 kcal counted at the console while paused.
        console.strokes += 28
        console.distance += 140
        console.calories += 5
        engine.feed(console.reading(), at: s(30))
        #expect(engine.shown(at: s(30)) == (30, 3, 3))
        console.runState = .running
        engine.feed(console.reading(), at: s(31))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(31)) == (30, 3, 3))
        engine.feed(console.stroke(), at: s(32))
        #expect(engine.shown(at: s(32)) == (40, 4, 4))
    }

    @Test func connectionPauseDropsIncreaseOnReconnectIncludingStroke() {
        var console = Console()
        var engine = running(&console)
        engine.feed(nil, connected: false, at: s(4))
        #expect(engine.phase == .paused(.connection))
        engine.feed(console.stroke(), connected: true, at: s(30))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(30)) == (30, 3, 3))
        engine.feed(console.stroke(), at: s(31))
        #expect(engine.shown(at: s(31)) == (40, 4, 4))
    }

    @Test func counterResetDuringPauseLosesAndDoublesNothing() {
        var console = Console()
        var engine = running(&console)
        console.runState = .paused
        engine.feed(console.reading(), at: s(4))
        // Console power cycle: counters restart at 0, then count 2 strokes while paused.
        console.distance = 0
        console.calories = 0
        console.strokes = 0
        engine.feed(console.reading(), at: s(10))
        engine.feed(console.stroke(), at: s(11))
        engine.feed(console.stroke(), at: s(12))
        #expect(engine.shown(at: s(12)) == (30, 3, 3))
        console.runState = .running
        engine.feed(console.reading(), at: s(13))
        engine.feed(console.stroke(), at: s(14))
        #expect(engine.shown(at: s(14)) == (40, 4, 4))
    }

    @Test func readingThatArrivesWithTheConnectionDropCountsWhenRunning() {
        var console = Console()
        var engine = running(&console)
        engine.feed(console.stroke(), connected: false, at: s(4))
        #expect(engine.phase == .paused(.connection))
        #expect(engine.shown(at: s(4)) == (40, 4, 4))
    }

    @Test func userPauseDuringConnectionLossDropsTheGap() {
        var console = Console()
        var engine = running(&console)
        engine.feed(nil, connected: false, at: s(4))
        engine.pause(at: s(5))
        #expect(engine.phase == .paused(.user))
        // Reconnect long after the grace window with strokes counted while disconnected.
        console.strokes += 12
        console.distance += 60
        console.calories += 2
        engine.feed(console.stroke(), connected: true, at: s(30))
        #expect(engine.shown(at: s(30)) == (30, 3, 3))
        // Back on the link: the next stroke resumes the user pause and counts.
        engine.feed(console.stroke(), at: s(31))
        #expect(engine.phase == .running)
        #expect(engine.shown(at: s(31)) == (40, 4, 4))
    }

    @Test func resultUsesCorrectedTotals() {
        var console = Console()
        var engine = running(&console)
        console.runState = .paused
        engine.feed(console.reading(), at: s(4))
        console.strokes += 28
        console.distance += 140
        console.calories += 5
        engine.feed(console.reading(), at: s(30))
        console.runState = .running
        engine.feed(console.reading(), at: s(31))
        for t in 32...41 { engine.feed(console.stroke(), at: s(Double(t))) }
        let result = engine.end(at: s(42))
        #expect(result?.distanceMeters == 130)
        #expect(result?.strokes == 13)
        #expect(result?.calories == 13)
    }

    @Test func distanceTargetIsNotReachedByDroppedMeters() {
        var console = Console()
        var engine = SessionEngine(target: .distance(meters: 100), level: 9, levelRange: 1...24,
                                   kind: .motorised, autoPause: true, reading: console.reading(),
                                   at: .zero)
        for t in 1...3 { engine.feed(console.stroke(), at: s(Double(t))) }
        console.runState = .paused
        engine.feed(console.reading(), at: s(4))
        console.strokes += 28
        console.distance += 140
        engine.feed(console.reading(), at: s(20))
        console.runState = .running
        engine.feed(console.reading(), at: s(21))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(21)).targetProgress == 0.3)
    }

    @Test func totalsNeverNegativeAfterAccumulatorZeroedDuringPause() {
        var console = Console()
        var engine = running(&console)
        engine.pause(at: s(4))
        // Debug "Reset totals": the accumulator restarts at 0, below the baseline.
        console.counters.zeroTotals()
        engine.feed(console.reading(), at: s(10))
        let shown = engine.shown(at: s(10))
        #expect(shown.distance >= 0 && shown.calories >= 0 && shown.strokes >= 0)
    }
}
