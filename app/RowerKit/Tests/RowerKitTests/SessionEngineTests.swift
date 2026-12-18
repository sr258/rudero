import Testing
@testable import RowerKit

/// Feeds console values through a `CounterAccumulator` like `RowerLink` does.
private struct Console {
    var counters = CounterAccumulator()
    var distance = 0
    var calories = 0
    var strokes = 0
    var runState: RunState?
    var level: Int?
    var levelFlag = false

    mutating func reading() -> RowerReading {
        counters.add(distanceMeters: distance, calories: calories, strokeCount: strokes)
        return RowerReading(strokeRate: 24, strokeCount: strokes, distanceMeters: distance,
                            calories: calories, gripHeartRate: 120, consoleRunState: runState,
                            consoleLevel: level, levelChangedAtConsole: levelFlag,
                            totals: counters)
    }

    /// One stroke: +1 stroke, +10 m.
    mutating func stroke() -> RowerReading {
        strokes += 1
        distance += 10
        return reading()
    }
}

private func s(_ seconds: Double) -> Duration { .milliseconds(Int(seconds * 1000)) }

private func makeEngine(target: SessionTarget? = nil, level: Int = 9, autoPause: Bool = true,
                        console: inout Console) -> SessionEngine {
    SessionEngine(target: target, level: level, levelRange: 1...24, kind: .motorised,
                  autoPause: autoPause, reading: console.reading(), at: .zero)
}

extension SessionEngine {
    fileprivate mutating func feed(_ reading: RowerReading?, connected: Bool = true, at: Duration) {
        // Like the app: a reading carries the time it was received.
        var reading = reading
        if reading?.receivedAt == .zero { reading?.receivedAt = at }
        update(reading: reading, connected: connected, levelRange: levelRange, kind: kind, at: at)
    }
}

struct SessionEngineTests {
    // MARK: Start (UC-05 AC2)

    @Test func readyUntilFirstStroke() {
        var console = Console(distance: 500, calories: 30, strokes: 200)
        var engine = makeEngine(console: &console)
        engine.feed(console.reading(), at: s(1))
        engine.feed(console.reading(), at: s(30))
        #expect(engine.phase == .ready)
        #expect(engine.elapsed(at: s(30)) == .zero)
        engine.feed(console.stroke(), at: s(31))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(33)) == .seconds(2))
    }

    @Test func startButton() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.start(at: s(5))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(7)) == .seconds(2))
    }

    /// In ready the engine sends `running`, so a console change to `running` equals the sent
    /// state and is treated as an echo (Decision 6); the first stroke starts the session.
    @Test func consoleChangeToRunningInReadyIsTreatedAsEcho() {
        // Console reports paused first (stored), then a change to running.
        var console = Console(runState: .paused)
        var engine = makeEngine(console: &console)
        engine.feed(console.reading(), at: s(1))
        #expect(engine.phase == .ready)
        // Echo of `running` (what the engine sends in ready) is ignored.
        console.runState = .running
        engine.feed(console.reading(), at: s(2))
        #expect(engine.phase == .ready)
    }

    @Test func consoleEchoInReadyIsIgnored() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.feed(console.reading(), at: s(1))
        engine.feed(console.reading(), at: s(2))
        #expect(engine.phase == .ready)
    }

    @Test func consolePausedDuringUserPauseBecomesConsolePause() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.start(at: s(0))
        engine.pause(at: s(20))
        #expect(engine.desired.runState == .running)
        console.runState = .running    // echo of our command: ignored
        engine.feed(console.reading(), at: s(21))
        #expect(engine.phase == .paused(.user))
        console.runState = .paused     // console Pause button
        engine.feed(console.reading(), at: s(25))
        #expect(engine.phase == .paused(.console))
        #expect(engine.desired.runState == .paused)
        #expect(engine.elapsed(at: s(26)) == .seconds(20))
        console.runState = .running    // console Start button
        engine.feed(console.reading(), at: s(30))
        #expect(engine.phase == .running)
    }

    @Test func pauseWhileConsolePausedStaysConsole() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        console.runState = .paused
        engine.feed(console.reading(), at: s(5))
        #expect(engine.phase == .paused(.console))
        engine.pause(at: s(6))
        #expect(engine.phase == .paused(.console))
        #expect(engine.desired.runState == .paused)
    }

    @Test func userPauseCommandBytesEqualRunning() {
        var console = Console()
        var engine = makeEngine(level: 10, console: &console)
        engine.start(at: s(0))
        engine.pause(at: s(5))
        let d = engine.desired
        #expect(d.runState == .running)
        #expect(d.level == 10)
        #expect(RowerCommand(runState: d.runState, level: d.level).bytes
                == RowerCommand(runState: .running, level: 10).bytes)
        // Device-command table: running at level 10, same as .running (level unchanged).
        #expect(RowerCommand(runState: d.runState, level: d.level).bytes == [0x20, 0x01, 0x0A, 0x00, 0x2B])
    }

    @Test func consoleRunningEchoDuringUserPauseIsIgnored() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.reading(), at: s(2))
        console.runState = .paused     // console Pause, then its Start button: a real console resume
        engine.feed(console.reading(), at: s(3))
        console.runState = .running
        engine.feed(console.reading(), at: s(4))
        #expect(engine.phase == .running)
        engine.pause(at: s(5))
        engine.feed(console.reading(), at: s(6))   // console keeps reporting running: echo
        #expect(engine.phase == .paused(.user))
        #expect(engine.elapsed(at: s(7)) == .seconds(3))
    }

    @Test func consolePauseCommandBytesStayPaused() {
        var console = Console(runState: .running)
        var engine = makeEngine(level: 10, console: &console)
        engine.feed(console.stroke(), at: s(1))
        console.runState = .paused
        engine.feed(console.reading(), at: s(5))
        #expect(engine.phase == .paused(.console))
        let d = engine.desired
        #expect(RowerCommand(runState: d.runState, level: d.level).bytes == [0x20, 0x02, 0x0A, 0x00, 0x2C])
    }

    // MARK: Console following (UC-08 AC2)

    @Test func consolePauseAndRepeatDoesNotRePause() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        #expect(engine.phase == .running)
        console.runState = .paused
        engine.feed(console.reading(), at: s(5))
        #expect(engine.phase == .paused(.console))
        #expect(engine.desired.runState == .paused)
        engine.resume(at: s(8))
        // The console keeps repeating `paused`: no change, no re-pause.
        engine.feed(console.reading(), at: s(9))
        engine.feed(console.reading(), at: s(10))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(10)) == .seconds(6))
    }

    @Test func consoleStoppedPauses() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.start(at: .zero)
        engine.feed(console.reading(), at: s(1))
        console.runState = .stopped
        engine.feed(console.reading(), at: s(3))
        #expect(engine.phase == .paused(.console))
    }

    @Test func readingsWithoutConsoleStateDoNotResetIt() {
        var console = Console(runState: .running)
        var engine = makeEngine(console: &console)
        engine.start(at: .zero)
        console.runState = .paused
        engine.feed(console.reading(), at: s(1))
        engine.resume(at: s(2))
        console.runState = nil
        engine.feed(console.reading(), at: s(3))
        console.runState = .paused
        engine.feed(console.reading(), at: s(4))
        #expect(engine.phase == .running)
    }

    // MARK: Auto-pause (UC-08 AC3)

    @Test func autoPauseAfter10sAndStrokeResumes() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.stroke(), at: s(3))
        engine.feed(console.reading(), at: s(12.9))
        #expect(engine.phase == .running)
        engine.feed(console.reading(), at: s(14))
        #expect(engine.phase == .paused(.auto))
        // Clock stopped at detection time (3 s + 10 s), started at 1 s.
        #expect(engine.elapsed(at: s(20)) == .seconds(12))
        #expect(engine.desired.runState == .running)
        engine.feed(console.stroke(), at: s(30))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(31)) == .seconds(13))
    }

    /// UC-08 AC2: console Pause while auto-paused follows the console; Start resumes.
    @Test func consolePauseDuringAutoPause() {
        var console = Console(runState: .running)
        var engine = makeEngine(level: 9, console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.reading(), at: s(12))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.desired.runState == .running)
        let elapsed = engine.elapsed(at: s(12))
        console.runState = .paused
        engine.feed(console.reading(), at: s(20))
        #expect(engine.phase == .paused(.console))
        #expect(engine.desired.runState == .paused)
        #expect(engine.desired.level == 9)
        #expect(engine.elapsed(at: s(30)) == elapsed)
        var link = RowerLink()
        #expect(link.nextCommand(for: engine.desired, at: .zero).bytes == [0x20, 0x02, 0x09, 0x00, 0x2B])
        console.runState = .running
        engine.feed(console.reading(), at: s(31))
        #expect(engine.phase == .running)
    }

    @Test func autoPauseFromEnteringRunning() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.start(at: s(2))
        engine.feed(nil, at: s(12))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.elapsed(at: s(12)) == .seconds(10))
    }

    @Test func autoPauseOff() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.reading(), at: s(60))
        #expect(engine.phase == .running)
    }

    @Test func strokeWithinGraceDoesNotResumeNextAfterGraceDoes() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.pause(at: s(5))
        engine.feed(console.stroke(), at: s(6))
        #expect(engine.phase == .paused(.user))
        #expect(engine.elapsed(at: s(7)) == .seconds(4))
        engine.feed(console.stroke(), at: s(7.9))
        #expect(engine.phase == .paused(.user))
        engine.feed(console.stroke(), at: s(8))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(9)) == .seconds(5))
    }

    @Test func repeatedPauseKeepsFirstGraceStart() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.pause(at: s(5))
        engine.pause(at: s(7))
        engine.feed(console.stroke(), at: s(8))
        #expect(engine.phase == .running)
    }

    @Test func userPauseResumesByStrokeWithAutoPauseOff() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.pause(at: s(5))
        engine.feed(console.stroke(), at: s(10))
        #expect(engine.phase == .running)
    }

    @Test func pauseFromAutoPauseStartsGrace() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.reading(), at: s(12))
        #expect(engine.phase == .paused(.auto))
        engine.pause(at: s(20))
        #expect(engine.phase == .paused(.user))
        engine.feed(console.stroke(), at: s(21))
        #expect(engine.phase == .paused(.user))
        engine.feed(console.stroke(), at: s(23))
        #expect(engine.phase == .running)
    }

    // MARK: Connection (UC-02)

    @Test func connectionLossPausesReconnectStaysPausedStrokeResumes() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        let last = console.reading()
        engine.feed(last, connected: false, at: s(5))
        #expect(engine.phase == .paused(.connection))
        #expect(engine.desired.runState == .running)
        engine.feed(last, connected: false, at: s(8))
        engine.feed(last, connected: true, at: s(9))
        engine.feed(console.reading(), connected: true, at: s(10))
        #expect(engine.phase == .paused(.connection))
        #expect(engine.elapsed(at: s(10)) == .seconds(4))
        engine.feed(console.stroke(), at: s(11))
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(12)) == .seconds(5))
    }

    /// A 5 s gap without new readings while still connected (the device's grace, S11c
    /// Decisions 2-3): the session keeps running and the strokes rowed meanwhile are counted
    /// when the frames return.
    @Test func readingGapWithinGraceKeepsRunningAndCatchesUp() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        let last = console.stroke()
        engine.feed(last, at: s(2))
        #expect(engine.phase == .running)
        // 1 s ticks with the unchanged last reading, and one without any reading.
        for t in 3...6 { engine.feed(last, at: s(Double(t))) }
        engine.feed(nil, at: s(7))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(7)).strokes == 2)
        // Frames return with 5 strokes rowed during the gap.
        for _ in 0..<4 { _ = console.stroke() }
        engine.feed(console.stroke(), at: s(7.5))
        #expect(engine.phase == .running)
        let snap = engine.snapshot(at: s(8))
        #expect(snap.strokes == 7)
        #expect(snap.distanceMeters == 70)
        #expect(snap.elapsed == .seconds(7))
    }

    @Test func resumeAfterReconnect() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.start(at: .zero)
        engine.feed(console.reading(), connected: false, at: s(5))
        engine.feed(console.reading(), connected: true, at: s(6))
        engine.resume(at: s(7))
        #expect(engine.phase == .running)
    }

    @Test func readyWhileDisconnectedIgnoresStrokes() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.reading(), connected: false, at: s(1))
        engine.feed(console.stroke(), connected: false, at: s(2))
        #expect(engine.phase == .ready)
        console.runState = .paused
        engine.feed(console.reading(), connected: false, at: s(3))
        #expect(engine.phase == .ready)
    }

    @Test func startWhileDisconnectedInReadyIsIgnored() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.reading(), connected: false, at: s(1))
        engine.start(at: s(2))
        #expect(engine.phase == .ready)
        #expect(engine.elapsed(at: s(5)) == .zero)
        engine.feed(console.reading(), connected: true, at: s(6))
        engine.start(at: s(7))
        #expect(engine.phase == .running)
    }

    @Test func resumeWhileDisconnectedWaitsForStroke() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.pause(at: s(5))
        engine.feed(console.reading(), connected: false, at: s(6))
        engine.resume(at: s(7))
        #expect(engine.phase == .paused(.connection))
        #expect(engine.desired.runState == .running)
        #expect(engine.elapsed(at: s(9)) == .seconds(4))
        engine.feed(console.reading(), connected: true, at: s(10))
        engine.feed(console.stroke(), at: s(11))
        #expect(engine.phase == .running)
    }

    @Test func endWhilePausedByConnectionGivesResult() throws {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.stroke(), at: s(9))
        engine.feed(console.reading(), connected: false, at: s(16))
        let ended = engine.end(at: s(30))
        let result = try #require(ended)
        #expect(result.elapsed == .seconds(15))
        #expect(result.distanceMeters == 20)
        #expect(!result.targetReached)
        #expect(engine.phase == .ended(.user))
        #expect(engine.desired.runState == .paused)
    }

    // MARK: Baseline (UC-05 AC3, UC-02 AC3)

    @Test func valuesAreDifferencesToBaseline() {
        var console = Console(distance: 1000, calories: 50, strokes: 300)
        var engine = makeEngine(console: &console)
        #expect(engine.snapshot(at: .zero).distanceMeters == 0)
        console.calories = 52
        engine.feed(console.stroke(), at: s(1))
        let snap = engine.snapshot(at: s(1))
        #expect(snap.distanceMeters == 10)
        #expect(snap.strokes == 1)
        #expect(snap.calories == 2)
        #expect(snap.strokeRate == 24)
        #expect(snap.heartRate == 120)
    }

    @Test func counterResetDuringSession() {
        var console = Console(distance: 1000, calories: 50, strokes: 300)
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.stroke(), at: s(3))
        // Console resets its counters (reconnect / power cycle).
        console.distance = 0
        console.calories = 0
        console.strokes = 0
        engine.feed(console.reading(), at: s(4))
        engine.feed(console.stroke(), at: s(5))
        let snap = engine.snapshot(at: s(5))
        #expect(snap.distanceMeters == 30)
        #expect(snap.strokes == 3)
        #expect(snap.calories == 0)
    }

    @Test func baselineFromFirstReadingWhenNone() {
        var console = Console(distance: 400, calories: 20, strokes: 100)
        var engine = SessionEngine(target: nil, level: 9, levelRange: 1...24, kind: .motorised,
                                   autoPause: true, reading: nil, at: .zero)
        engine.feed(console.reading(), at: s(1))
        #expect(engine.phase == .ready)
        #expect(engine.snapshot(at: s(1)).distanceMeters == 0)
        engine.feed(console.stroke(), at: s(2))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(2)).distanceMeters == 10)
    }

    // MARK: Desired state (UC-05 AC3, UC-08 AC1)

    @Test func desiredStatePerPhase() {
        var console = Console()
        var engine = makeEngine(level: 7, console: &console)
        #expect(engine.desired == DesiredState(runState: .running, level: 7))   // ready
        engine.start(at: .zero)
        #expect(engine.desired.runState == .running)
        engine.feed(nil, at: s(11))                                            // auto
        #expect(engine.phase == .paused(.auto))
        #expect(engine.desired.runState == .running)
        engine.pause(at: s(12))                                                // user
        #expect(engine.phase == .paused(.user))
        #expect(engine.desired.runState == .running)                           // soft pause
        engine.resume(at: s(13))
        engine.feed(nil, connected: false, at: s(14))                          // connection
        #expect(engine.desired.runState == .running)
        engine.end(at: s(15))
        // S03 F2: ended keeps the level on the console (*paused*, never *stopped* with level 00).
        #expect(engine.desired == DesiredState(runState: .paused, level: 7))
    }

    // MARK: Level (UC-07)

    @Test func levelClampedOnInitAndChange() {
        var console = Console()
        var engine = makeEngine(level: 30, console: &console)
        #expect(engine.level == 24)
        engine.changeLevel(by: 1)
        #expect(engine.level == 24)
        engine.changeLevel(by: -30)
        #expect(engine.level == 1)
        engine.changeLevel(by: 4)
        #expect(engine.desired.level == 5)
    }

    @Test func levelReclampedWhenRangeChanges() {
        var console = Console()
        var engine = makeEngine(level: 20, console: &console)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...16,
                      kind: .motorised, at: s(1))
        #expect(engine.level == 16)
        engine.changeLevel(by: 1)
        #expect(engine.level == 16)
    }

    @Test func consoleLevelTakenOverOnlyWhenNew() {
        var console = Console()
        var engine = makeEngine(level: 9, console: &console)
        console.level = 3
        console.levelFlag = true
        engine.feed(console.reading(), at: s(1))
        #expect(engine.level == 3)
        // User taps + while the console still repeats 3 with the flag set.
        engine.changeLevel(by: 2)
        engine.feed(console.reading(), at: s(2))
        engine.feed(console.reading(), at: s(3))
        #expect(engine.level == 5)
        // A new console value is taken over (clamped).
        console.level = 30
        engine.feed(console.reading(), at: s(4))
        #expect(engine.level == 24)
    }

    @Test func sameConsoleLevelTakenOverAgainAfterFlagCleared() {
        var console = Console(level: 3, levelFlag: true)
        var engine = makeEngine(level: 9, console: &console)
        engine.feed(console.reading(), at: s(1))
        #expect(engine.level == 3)
        console.levelFlag = false
        engine.feed(console.reading(), at: s(2))
        engine.changeLevel(by: 4)
        // The user goes back to 3 at the console: a new console change.
        console.levelFlag = true
        engine.feed(console.reading(), at: s(3))
        #expect(engine.level == 3)
    }

    @Test func consoleLevelIgnoredWithoutFlag() {
        var console = Console(level: 3)
        var engine = makeEngine(level: 9, console: &console)
        engine.feed(console.reading(), at: s(1))
        #expect(engine.level == 9)
    }

    @Test func manualKeepsLevel() {
        var console = Console()
        var engine = makeEngine(level: 9, console: &console)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .manual, at: s(1))
        #expect(engine.kind == .manual)
        #expect(engine.level == 9)
    }

    // MARK: Heart rate (UC-03 AC3)

    @Test func heartRateStrapWinsOverRower() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .motorised, strapHeartRate: 90, at: s(1))
        var snap = engine.snapshot(at: s(1))
        #expect(snap.heartRate == 90 && snap.heartRateSource == .strap)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .motorised, strapHeartRate: nil, at: s(2))
        snap = engine.snapshot(at: s(2))
        #expect(snap.heartRate == 120 && snap.heartRateSource == .rower)
    }

    /// UC-03 AC5: without the rower, its last heart rate is not shown; a strap still is.
    @Test func rowerHeartRateIgnoredWhileDisconnected() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .motorised, at: s(1))
        #expect(engine.snapshot(at: s(1)).heartRate == 120)
        engine.update(reading: nil, connected: false, levelRange: 1...24,
                      kind: .motorised, at: s(2))
        var snap = engine.snapshot(at: s(2))
        #expect(snap.heartRate == nil && snap.heartRateSource == nil)
        engine.update(reading: nil, connected: false, levelRange: 1...24,
                      kind: .motorised, strapHeartRate: 101, at: s(3))
        snap = engine.snapshot(at: s(3))
        #expect(snap.heartRate == 101 && snap.heartRateSource == .strap)
    }

    @Test func heartRateFrozenAfterEnd() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .motorised, strapHeartRate: 90, at: s(1))
        engine.end(at: s(2))
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24,
                      kind: .motorised, strapHeartRate: 150, at: s(3))
        let snap = engine.snapshot(at: s(3))
        #expect(snap.heartRate == 90 && snap.heartRateSource == .strap)
    }

    // MARK: Targets (UC-06)

    @Test func distanceTargetReached() throws {
        var console = Console()
        var engine = makeEngine(target: .distance(meters: 100), console: &console)
        for i in 1...9 { engine.feed(console.stroke(), at: s(Double(2 * i))) }
        var snap = engine.snapshot(at: s(18))
        #expect(snap.targetRemaining == 10)
        #expect(snap.targetProgress == 0.9)
        engine.feed(console.stroke(), at: s(20))
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.desired.runState == .paused)
        let result = try #require(engine.result)
        #expect(result.targetReached)
        #expect(result.distanceMeters == 100)
        #expect(result.elapsed == .seconds(18))
        snap = engine.snapshot(at: s(25))
        #expect(snap.targetProgress == 1)
        #expect(snap.targetRemaining == 0)
        #expect(snap.elapsed == .seconds(18))
    }

    @Test func caloriesTargetReached() {
        var console = Console()
        var engine = makeEngine(target: .calories(5), console: &console)
        engine.feed(console.stroke(), at: s(1))
        console.calories = 4
        engine.feed(console.stroke(), at: s(3))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(3)).targetRemaining == 1)
        console.calories = 5
        engine.feed(console.stroke(), at: s(5))
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.result?.calories == 5)
    }

    @Test func strokesTargetReached() {
        var console = Console()
        var engine = makeEngine(target: .strokes(3), console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.stroke(), at: s(3))
        #expect(engine.phase == .running)
        engine.feed(console.stroke(), at: s(5))
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.result?.strokes == 3)
    }

    @Test func timeTargetExactlyAtBoundary() throws {
        var console = Console()
        var engine = makeEngine(target: .time(seconds: 60), autoPause: false, console: &console)
        engine.start(at: s(10))
        engine.feed(nil, at: s(69.999))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(69.5)).targetRemaining == 1)
        engine.feed(nil, at: s(70))
        #expect(engine.phase == .ended(.targetReached))
        #expect(try #require(engine.result).elapsed == .seconds(60))
    }

    @Test func timeTargetEndsAtTargetTimeWhenTickIsLate() throws {
        var console = Console()
        var engine = makeEngine(target: .time(seconds: 60), autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.pause(at: s(20))
        engine.resume(at: s(30))
        engine.feed(nil, at: s(70.8))
        #expect(engine.phase == .ended(.targetReached))
        #expect(try #require(engine.result).elapsed == .seconds(60))
        let snap = engine.snapshot(at: s(70.8))
        #expect(snap.targetRemaining == 0)
        #expect(snap.targetProgress == 1)
    }

    @Test func autoPauseBeforeTimeTarget() {
        var console = Console()
        var engine = makeEngine(target: .time(seconds: 15), console: &console)
        engine.start(at: .zero)
        engine.feed(nil, at: s(20))   // auto-pause at 10 s comes first
        #expect(engine.phase == .paused(.auto))
        #expect(engine.elapsed(at: s(20)) == .seconds(10))
    }

    @Test func targetNotCountedWhileReady() {
        var console = Console()
        var engine = makeEngine(target: .time(seconds: 60), console: &console)
        engine.feed(nil, at: s(120))
        #expect(engine.phase == .ready)
        #expect(engine.snapshot(at: s(120)).targetRemaining == 60)
        #expect(engine.snapshot(at: s(120)).targetProgress == 0)
    }

    @Test func targetReachedInUnder10sGivesResult() throws {
        var console = Console()
        var engine = makeEngine(target: .distance(meters: 20), console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.feed(console.stroke(), at: s(3))
        #expect(engine.phase == .ended(.targetReached))
        #expect(try #require(engine.result).elapsed == .seconds(2))
        let ended = engine.end(at: s(4))
        #expect(ended == engine.result)
    }

    @Test func noTargetHasNoProgress() {
        var console = Console()
        let engine = makeEngine(console: &console)
        #expect(engine.snapshot(at: .zero).targetProgress == nil)
        #expect(engine.snapshot(at: .zero).targetRemaining == nil)
    }

    // MARK: End (UC-08 AC4, AC5)

    @Test func endUnder10sIsDiscarded() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.start(at: .zero)
        let ended = engine.end(at: s(9.9))
        #expect(ended == nil)
        #expect(engine.phase == .ended(.user))
        #expect(engine.result == nil)
    }

    @Test func endInReadyIsDiscarded() {
        var console = Console()
        var engine = makeEngine(console: &console)
        let ended = engine.end(at: s(60))
        #expect(ended == nil)
    }

    @Test func averagePace() throws {
        var console = Console(distance: 2000)
        var engine = makeEngine(autoPause: false, console: &console)
        engine.start(at: .zero)
        console.distance += 500
        engine.feed(console.reading(), at: s(60))
        let ended = engine.end(at: s(120))
        let result = try #require(ended)
        #expect(result.elapsed == .seconds(120))
        #expect(result.distanceMeters == 500)
        #expect(result.averagePace == .seconds(120))
        #expect(result.target == nil)
    }

    @Test func averagePaceNilWithoutDistance() throws {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.start(at: .zero)
        let ended = engine.end(at: s(30))
        #expect(try #require(ended).averagePace == nil)
    }

    @Test func updatesAfterEndAreIgnored() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.feed(console.stroke(), at: s(1))
        engine.end(at: s(20))
        let snap = engine.snapshot(at: s(20))
        engine.feed(console.stroke(), at: s(21))
        engine.changeLevel(by: 1)
        #expect(engine.snapshot(at: s(30)) == snap)
    }

    // MARK: Idempotency, pace

    @Test func updateIsIdempotent() {
        var console = Console()
        var engine = makeEngine(console: &console)
        let r = console.stroke()
        engine.feed(r, at: s(1))
        let once = engine.snapshot(at: s(1))
        engine.feed(r, at: s(1))
        engine.feed(r, at: s(1))
        #expect(engine.snapshot(at: s(1)) == once)
    }

    @Test func paceWhileRunningAndResetOnResume() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        for i in 1...6 { engine.feed(console.stroke(), at: s(Double(2 * i))) }
        // One stroke per 2 s = 30 SPM; below 1000 m the pace assumes 5 m per stroke: 200 s.
        #expect(engine.snapshot(at: s(12)).pace == .seconds(200))
        engine.pause(at: s(13))
        #expect(engine.snapshot(at: s(13)).pace == nil)
        engine.resume(at: s(40))
        #expect(engine.snapshot(at: s(40)).pace == nil)
        engine.feed(console.stroke(), at: s(41))
        engine.feed(console.stroke(), at: s(43))
        engine.feed(console.stroke(), at: s(45))
        #expect(engine.snapshot(at: s(45)).pace == nil)   // 4 s span after the reset
        engine.feed(console.stroke(), at: s(47))
        #expect(engine.snapshot(at: s(47)).pace == .seconds(200))
    }

    /// The app's tick passes the latest reading again: after a tapped resume the reading from
    /// before the pause must not become a stroke-rate point (it would stretch the span and
    /// lower the rate).
    @Test func tappedResumeIgnoresTheStaleReading() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        var last = console.reading()
        for i in 1...6 {
            last = console.stroke()
            last.receivedAt = s(Double(2 * i))
            engine.feed(last, at: s(Double(2 * i)))
        }
        engine.pause(at: s(13))
        engine.resume(at: s(20))
        engine.feed(last, at: s(20.5))   // tick with the reading received at 12 s
        for t in [21.0, 23, 25] { engine.feed(console.stroke(), at: s(t)) }
        #expect(engine.snapshot(at: s(25)).countStrokeRate == 24)   // warming up: console value
        engine.feed(console.stroke(), at: s(27))
        #expect(engine.snapshot(at: s(27)).countStrokeRate == 30)
        #expect(engine.snapshot(at: s(27)).pace == .seconds(200))
    }

    /// S06 K15: in a rest phase (no auto-pause) the pace shows `--:--` once the user has not
    /// rowed for 10 s, while the session keeps running.
    @Test func paceNilWhenIdleWithoutAutoPause() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        for i in 1...5 { engine.feed(console.stroke(), at: s(Double(2 * i))) }
        engine.feed(console.reading(), at: s(20))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(20)).pace != nil)
        engine.feed(console.reading(), at: s(21))
        #expect(engine.snapshot(at: s(21)).pace == nil)
    }

    // MARK: Stroke rate and rower heart rate smoothing (S06 K16, K17)

    /// Console source: the mean of the stroke durations over 20 s; a spike moves it little.
    @Test func consoleSmoothedSpikeIsDamped() {
        var console = Console()
        var engine = makeEngine(console: &console)
        engine.strokeRateSource = .consoleSmoothed
        var shown: [Int] = []
        for (i, rate) in [20, 20, 28, 20, 20, 24, 24, 24].enumerated() {
            var reading = console.stroke()
            reading.strokeRate = rate
            reading.strokeRateAt = s(Double(2 * i + 1))
            engine.feed(reading, at: s(Double(2 * i + 1)))
            // The stroke-count frame in between keeps the rate: no new reading.
            engine.feed(reading, at: s(Double(2 * i + 2)))
            shown.append(engine.snapshot(at: s(Double(2 * i + 2))).strokeRate ?? -1)
        }
        // The first reading starts the session and shows until the next one; the spike
        // 20, 20, 28 reaches 23 only (the median of 3 showed 20).
        #expect(shown[0] == 20)
        #expect(shown.allSatisfy { (19...23).contains($0) }, "\(shown)")
        #expect(shown[7] > shown[3])
    }

    @Test func strokeRateSourceCanSwitchMidSession() throws {
        var console = Console()
        var engine = makeEngine(console: &console)
        for i in 0..<8 {
            var reading = console.stroke()   // one stroke per 2 s: 30 SPM by count
            reading.strokeRate = 20
            reading.strokeRateAt = s(Double(2 * i + 2))
            engine.feed(reading, at: s(Double(2 * i + 2)))
        }
        let byCount = engine.snapshot(at: s(16))
        #expect(byCount.strokeRate == 30)
        #expect(byCount.countStrokeRate == 30)
        #expect(byCount.consoleStrokeRate == 20)
        engine.strokeRateSource = .consoleSmoothed
        let byConsole = engine.snapshot(at: s(16))
        #expect(byConsole.strokeRate == 20)
        #expect(byConsole.countStrokeRate == 30)
    }

    @Test func consoleSourceIsNilAfterTenSecondsWithoutStroke() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.strokeRateSource = .consoleSmoothed
        for i in 1...3 {
            var reading = console.stroke()
            reading.strokeRateAt = s(Double(2 * i))
            engine.feed(reading, at: s(Double(2 * i)))
        }
        #expect(engine.snapshot(at: s(7)).strokeRate == 24)
        engine.feed(console.reading(), at: s(17))
        #expect(engine.snapshot(at: s(17)).strokeRate == nil)   // 11 s after the last stroke (6 s)
    }

    @Test func strokeRateIsNilWhileReadyOrPaused() {
        var console = Console()
        var engine = makeEngine(console: &console)
        #expect(engine.snapshot(at: s(1)).strokeRate == nil)   // ready
        #expect(engine.snapshot(at: s(1)).consoleStrokeRate == 24)
        for i in 1...3 { engine.feed(console.stroke(), at: s(Double(i))) }
        #expect(engine.snapshot(at: s(3)).strokeRate != nil)
        engine.pause(at: s(4))
        let paused = engine.snapshot(at: s(4))
        #expect(paused.strokeRate == nil && paused.countStrokeRate == nil)
        engine.strokeRateSource = .consoleSmoothed
        #expect(engine.snapshot(at: s(4)).strokeRate == nil)
    }

    /// Soft user pause (UC-08 AC1) × stroke rate (UC-09 AC4) × one sample per second (UC-30
    /// AC8): the owner keeps rowing through Pause. Strokes in the grace time count to the
    /// totals but do not spike the rate after the stroke resume; no rate and no sample while
    /// paused; a source switch during the pause applies after the resume; `t` has no gaps.
    @Test func rowingThroughUserPauseKeepsRateAndSamplesConsistent() {
        var console = Console()
        var engine = makeEngine(console: &console)
        var recorder = WorkoutRecorder()
        var shown: [Int] = []
        // A stroke every 2.5 s (24 SPM), 1 s ticks in between.
        for tenth in stride(from: 10, through: 600, by: 5) {
            let at = s(Double(tenth) / 10)
            if tenth == 300 { engine.pause(at: at) }
            if tenth == 315 { engine.strokeRateSource = .consoleSmoothed }
            engine.feed(tenth % 25 == 0 ? console.stroke() : console.reading(), at: at)
            let snapshot = engine.snapshot(at: at)
            recorder.record(snapshot, kind: .motorised)
            if snapshot.phase == .paused(.user) {
                #expect(snapshot.strokeRate == nil && snapshot.countStrokeRate == nil)
                #expect(snapshot.consoleStrokeRate == 24)
            } else if let rate = snapshot.strokeRate {
                shown.append(rate)
            }
        }
        // Start at 2.5 s, pause at 30 s; the stroke at 32.5 s is in the grace time (still
        // counted), the one at 35 s resumes.
        #expect(engine.phase == .running)
        #expect(engine.elapsed(at: s(60)) == s(52.5))
        #expect(engine.snapshot(at: s(60)).strokes == console.strokes)
        #expect(engine.snapshot(at: s(60)).strokeRate == 24)
        #expect(engine.snapshot(at: s(60)).countStrokeRate == 24)
        #expect(shown.allSatisfy { (18...30).contains($0) }, "\(shown)")
        #expect(recorder.samples.map(\.t) == Array(1...52))
    }

    /// I-04: after a pause the console count may jump; the window restarts on resume.
    @Test func strokeRateRestartsOnResume() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        for i in 1...10 { engine.feed(console.stroke(), at: s(Double(2 * i))) }
        engine.pause(at: s(21))
        console.strokes += 28
        engine.resume(at: s(40))
        engine.feed(console.reading(), at: s(40))
        for i in 1...3 {
            engine.feed(console.stroke(), at: s(40 + Double(2 * i)))
            let rate = engine.snapshot(at: s(40 + Double(2 * i))).strokeRate
            #expect(rate == nil || rate! < 40, "\(String(describing: rate))")
        }
    }

    /// Resume, no stroke, auto-pause off: the console value shows for 10 s, then nothing.
    @Test func consoleFallbackUntilTenSecondsWithoutStroke() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.start(at: s(1))
        engine.feed(console.reading(), at: s(1))
        #expect(engine.snapshot(at: s(5)).strokeRate == 24)
        #expect(engine.snapshot(at: s(11)).strokeRate == 24)
        #expect(engine.snapshot(at: s(12)).strokeRate == nil)
    }

    /// Device time (`receivedAt`) and session time come from different clocks (S11c review F1:
    /// the demo rower's clock starts with demo mode): the estimate uses session time only.
    @Test(arguments: [-100.0, 100.0])
    func strokeRateAndPaceIgnoreTheDeviceClock(offset: Double) {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        // 20 SPM: a stroke every 3 s, readings every second.
        for t in 1...30 {
            var reading = t % 3 == 0 ? console.stroke() : console.reading()
            reading.receivedAt = s(Double(t) + offset)
            engine.feed(reading, at: s(Double(t)))
            if t >= 10 {
                let snap = engine.snapshot(at: s(Double(t) + 0.5))
                #expect(snap.strokeRate.map { (17...23).contains($0) } == true, "rate at \(t) s: \(String(describing: snap.strokeRate))")
                #expect(snap.pace != nil, "pace at \(t) s")
            }
        }
        // No stroke for more than 10 s on the session clock: not rowing.
        for t in 31...42 {
            var reading = console.reading()
            reading.receivedAt = s(Double(t) + offset)
            engine.feed(reading, at: s(Double(t)))
        }
        #expect(engine.snapshot(at: s(42)).strokeRate == nil)
        #expect(engine.snapshot(at: s(42)).pace == nil)
    }

    @Test func rawZeroConsoleValueIsNotShown() {
        var console = Console()
        var engine = makeEngine(autoPause: false, console: &console)
        engine.start(at: s(1))
        var reading = console.reading()
        reading.strokeRate = 0
        engine.feed(reading, at: s(1))
        #expect(engine.snapshot(at: s(3)).strokeRate == nil)
    }

    @Test func rowerHeartRateIsSmoothedAndClearedWhenAbsent() {
        var console = Console()
        var engine = makeEngine(console: &console)
        var reading = console.reading()
        for (i, bpm) in [120, 120, 129, 132].enumerated() {
            reading.gripHeartRate = bpm
            reading.receivedAt = s(Double(i + 1))
            engine.feed(reading, at: s(Double(i + 1)))
        }
        // Mean of 120, 129, 132.
        #expect(engine.snapshot(at: s(4)).heartRate == 127)
        #expect(engine.snapshot(at: s(4)).heartRateSource == .rower)
        reading.gripHeartRate = nil
        reading.receivedAt = s(5)
        engine.feed(reading, at: s(5))
        #expect(engine.snapshot(at: s(5)).heartRate == nil)
        reading.gripHeartRate = 140
        reading.receivedAt = s(6)
        engine.feed(reading, at: s(6))
        #expect(engine.snapshot(at: s(6)).heartRate == 140)   // no old values mixed in
        // A strap value is not smoothed.
        engine.update(reading: reading, connected: true, levelRange: 1...24, kind: .motorised,
                      strapHeartRate: 90, at: s(7))
        #expect(engine.snapshot(at: s(7)).heartRate == 90)
    }

    // MARK: Intervals (UC-10 AC1, AC3, AC4)

    private func intervals(_ repetitions: Int, work: PhaseLength, rest: PhaseLength,
                           workLevel: Int? = nil, restLevel: Int? = nil) -> SessionTarget {
        .intervals(IntervalWorkout(repetitions: repetitions,
                                   work: IntervalPhase(length: work, level: workLevel),
                                   rest: IntervalPhase(length: rest, level: restLevel)))
    }

    private var eightByOne: SessionTarget {
        intervals(8, work: .time(seconds: 60), rest: .time(seconds: 60))
    }

    @Test func timedIntervalsEndExactlyAtTotalTime() throws {
        var console = Console()
        var engine = makeEngine(target: eightByOne, autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(nil, at: s(59.5))
        var status = try #require(engine.snapshot(at: s(59.5)).interval)
        #expect(status.phaseIndex == 0 && status.isWork && status.remainingSeconds == 1)
        engine.feed(nil, at: s(60))
        status = try #require(engine.snapshot(at: s(60)).interval)
        #expect(status.phaseIndex == 1 && !status.isWork && status.repetition == 1)
        #expect(status.remainingSeconds == 60)
        engine.feed(nil, at: s(899.9))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(899.9)).interval?.phaseIndex == 14)
        engine.feed(nil, at: s(905))
        #expect(engine.phase == .ended(.targetReached))
        let result = try #require(engine.result)
        #expect(result.elapsed == .seconds(900) && result.targetReached)
    }

    @Test func severalBoundariesInOneUpdate() throws {
        var console = Console()
        var engine = makeEngine(target: eightByOne, autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(nil, at: s(185))
        let status = try #require(engine.snapshot(at: s(185)).interval)
        #expect(status.phaseIndex == 3 && status.repetition == 2 && status.repetitions == 8)
        #expect(status.remainingSeconds == 55)
        #expect(abs(status.progress - 5.0 / 60) < 1e-9)
    }

    @Test func intervalsHaveNoTargetProgress() {
        var console = Console()
        var engine = makeEngine(target: eightByOne, console: &console)
        engine.start(at: .zero)
        let snapshot = engine.snapshot(at: s(5))
        #expect(snapshot.targetProgress == nil && snapshot.targetRemaining == nil)
        #expect(snapshot.interval != nil)
        #expect(makeEngine(target: .time(seconds: 60), console: &console).snapshot(at: .zero).interval == nil)
    }

    /// The phase ends with the reading that crosses its length; the next starts at that
    /// reading's distance (no overshoot carry-over).
    @Test func distancePhaseEndsAtCrossingReading() throws {
        var console = Console()
        let target = intervals(2, work: .distance(meters: 500), rest: .time(seconds: 90))
        var engine = makeEngine(target: target, autoPause: false, console: &console)
        for t in 1...48 { engine.feed(console.stroke(), at: s(Double(t))) }   // 480 m
        #expect(engine.snapshot(at: s(48)).interval?.remainingMeters == 20)
        console.strokes += 1
        console.distance += 30                                                 // 510 m
        engine.feed(console.reading(), at: s(49))
        var status = try #require(engine.snapshot(at: s(49)).interval)
        #expect(status.phaseIndex == 1 && status.remainingSeconds == 90)
        // Rest ends 90 s after the crossing reading (workout time 48 s → 138 s).
        engine.feed(console.reading(), at: s(138.9))
        #expect(engine.snapshot(at: s(138.9)).interval?.phaseIndex == 1)
        engine.feed(console.reading(), at: s(139))
        status = try #require(engine.snapshot(at: s(139)).interval)
        #expect(status.phaseIndex == 2 && status.remainingMeters == 500 && status.next == nil)
        for t in 140...189 { engine.feed(console.stroke(), at: s(Double(t))) }   // +500 m
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.result?.distanceMeters == 1_010)
    }

    @Test func restPhaseDoesNotAutoPauseWorkPhaseDoes() {
        var console = Console()
        var engine = makeEngine(target: eightByOne, console: &console)
        for t in 1...59 { engine.feed(console.stroke(), at: s(Double(t))) }
        // Rest 60…120 s without a stroke: no auto-pause.
        engine.feed(console.reading(), at: s(119.9))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(119.9)).interval?.phaseIndex == 1)
        // Work phase from 120 s without a stroke: auto-pause 10 s after its start.
        engine.feed(console.reading(), at: s(129.9))
        #expect(engine.phase == .running)
        engine.feed(console.reading(), at: s(135))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.elapsed(at: s(135)) == .seconds(130))
        #expect(engine.snapshot(at: s(135)).interval?.phaseIndex == 2)
    }

    @Test func userPauseInRestStopsThePhaseClock() throws {
        var console = Console()
        var engine = makeEngine(target: eightByOne, autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(nil, at: s(70))
        engine.pause(at: s(70))
        engine.feed(nil, at: s(200))
        var status = try #require(engine.snapshot(at: s(200)).interval)
        #expect(status.phaseIndex == 1 && status.remainingSeconds == 50)
        engine.resume(at: s(200))
        engine.feed(nil, at: s(249.5))
        #expect(engine.snapshot(at: s(249.5)).interval?.phaseIndex == 1)
        engine.feed(nil, at: s(250))
        status = try #require(engine.snapshot(at: s(250)).interval)
        #expect(status.phaseIndex == 2)
    }

    @Test func phaseLevelsAppliedFromReady() {
        var console = Console()
        let target = intervals(3, work: .time(seconds: 60), rest: .time(seconds: 60),
                               workLevel: 10, restLevel: 4)
        var engine = makeEngine(target: target, level: 9, autoPause: false, console: &console)
        #expect(engine.phase == .ready)
        #expect(engine.level == 10 && engine.desired == DesiredState(runState: .running, level: 10))
        engine.start(at: .zero)
        engine.feed(nil, at: s(60))
        #expect(engine.level == 4)
        engine.feed(nil, at: s(120))
        #expect(engine.level == 10)
    }

    @Test func phaseLevelClampedToDeviceRange() {
        var console = Console()
        let target = intervals(2, work: .time(seconds: 60), rest: .time(seconds: 60), workLevel: 20)
        let engine = SessionEngine(target: target, level: 5, levelRange: 1...16, kind: .motorised,
                                   autoPause: false, reading: console.reading(), at: .zero)
        #expect(engine.level == 16)
    }

    @Test func manualRowerIgnoresPhaseLevels() {
        var console = Console()
        let target = intervals(2, work: .time(seconds: 60), rest: .time(seconds: 60),
                               workLevel: 10, restLevel: 4)
        var engine = SessionEngine(target: target, level: 9, levelRange: 1...24, kind: .manual,
                                   autoPause: false, reading: console.reading(), at: .zero)
        #expect(engine.level == 9)
        engine.start(at: .zero)
        engine.feed(nil, at: s(60))
        #expect(engine.level == 9)
    }

    /// − / + is kept until the next phase that sets a level.
    @Test func manualLevelChangeKeptUntilNextPhaseLevel() {
        var console = Console()
        let target = intervals(2, work: .time(seconds: 60), rest: .time(seconds: 60), workLevel: 10)
        var engine = makeEngine(target: target, autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.changeLevel(by: 2)
        #expect(engine.level == 12)
        engine.feed(nil, at: s(60))     // rest without a level
        #expect(engine.level == 12)
        engine.feed(nil, at: s(120))    // work with level 10
        #expect(engine.level == 10)
    }

    @Test func countdownOnlyInTimedRest() {
        var console = Console()
        var engine = makeEngine(target: eightByOne, autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(nil, at: s(58.5))
        #expect(engine.snapshot(at: s(58.5)).interval?.countdown == nil)   // work, 2 s left
        engine.feed(nil, at: s(110))
        #expect(engine.snapshot(at: s(110)).interval?.countdown == nil)    // rest, 10 s left
        #expect(engine.snapshot(at: s(117.5)).interval?.countdown == 3)
        #expect(engine.snapshot(at: s(118.2)).interval?.countdown == 2)
        #expect(engine.snapshot(at: s(119.5)).interval?.countdown == 1)

        let byDistance = intervals(2, work: .time(seconds: 60), rest: .distance(meters: 50))
        var other = makeEngine(target: byDistance, autoPause: false, console: &console)
        other.start(at: .zero)
        other.feed(nil, at: s(60))
        let status = other.snapshot(at: s(60)).interval
        #expect(status?.isWork == false && status?.remainingMeters == 50 && status?.countdown == nil)
    }

    @Test func nextPhase() throws {
        var console = Console()
        let w = IntervalWorkout(repetitions: 2,
                                work: IntervalPhase(length: .time(seconds: 60), strokeRate: 24),
                                rest: IntervalPhase(length: .time(seconds: 30)))
        var engine = makeEngine(target: .intervals(w), autoPause: false, console: &console)
        engine.start(at: .zero)
        var status = try #require(engine.snapshot(at: s(1)).interval)
        #expect(status.next == w.phases[1] && status.strokeRate == 24)
        engine.feed(nil, at: s(60))
        status = try #require(engine.snapshot(at: s(60)).interval)
        #expect(status.next == w.phases[2] && status.strokeRate == nil)
        engine.feed(nil, at: s(95))
        status = try #require(engine.snapshot(at: s(95)).interval)
        #expect(status.phaseIndex == 2 && status.next == nil)
    }

    /// A phase boundary and the auto-pause time at the same instant: the boundary wins.
    @Test func phaseBoundaryWinsOverAutoPauseAtSameInstant() {
        var console = Console()
        var engine = makeEngine(target: eightByOne, console: &console)
        for t in 1...51 { engine.feed(console.stroke(), at: s(Double(t))) }   // running from 1 s
        // Work ends at 61 s (60 s workout time); auto-pause would also be due at 61 s.
        engine.feed(console.reading(), at: s(70))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(70)).interval?.phaseIndex == 1)
        engine.feed(console.reading(), at: s(140))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.elapsed(at: s(140)) == .seconds(130))
    }

    /// After a time boundary the next distance phase counts from the distance before the
    /// reading that triggered the boundary.
    @Test func distancePhaseAfterTimeBoundaryStartsAtPreviousDistance() {
        var console = Console()
        let target = intervals(2, work: .time(seconds: 60), rest: .distance(meters: 50))
        var engine = makeEngine(target: target, autoPause: false, console: &console)
        engine.start(at: .zero)
        for t in 1...59 { engine.feed(console.stroke(), at: s(Double(t))) }    // 590 m
        engine.feed(console.stroke(), at: s(62))                               // 600 m
        #expect(engine.snapshot(at: s(62)).interval?.remainingMeters == 40)
        for t in 63...65 { engine.feed(console.stroke(), at: s(Double(t))) }   // 630 m
        #expect(engine.snapshot(at: s(65)).interval?.phaseIndex == 1)
        engine.feed(console.stroke(), at: s(66))                               // 640 m
        #expect(engine.snapshot(at: s(66)).interval?.phaseIndex == 2)
    }

    // MARK: Resistance programs (UC-11, UC-07 AC5)

    private func program(_ id: Int = 0, minutes: Int = 15, peak: Int = 12) -> SessionTarget {
        .program(ProgramRun(programID: id, minutes: minutes, peakLevel: peak))
    }

    @Test func programLevelInReadyIsSegmentZero() {
        var console = Console()
        let engine = makeEngine(target: program(6), console: &console)   // Pyramid, 4 of max 12
        #expect(engine.desired.level == 4)
        let status = engine.snapshot(at: .zero).program
        #expect(status?.segment == 0)
        #expect(status?.levels.count == 20)
        // Segments 0 and 1 are both 4: the next different level is 5 at segment 2 (90 s).
        #expect(status?.nextLevel == 5)
        #expect(status?.secondsToNext == 90)
        #expect(status?.remainingSeconds == 900)
        #expect(engine.snapshot(at: .zero).interval == nil)
    }

    @Test func segmentChangeSetsLevel() {
        var console = Console()
        var engine = makeEngine(target: program(), autoPause: false, console: &console)  // Rising tide
        engine.start(at: .zero)
        #expect(engine.desired.level == 1)
        engine.feed(console.stroke(), at: s(44))
        #expect(engine.desired.level == 1)
        engine.feed(console.stroke(), at: s(45))
        #expect(engine.snapshot(at: s(45)).program?.segment == 1)
        #expect(engine.desired.level == 1)   // value 1 → 12/11 = 1.09 → 1
        engine.feed(console.stroke(), at: s(90))
        #expect(engine.desired.level == 2)   // value 2 → 2.18 → 2
        engine.feed(console.stroke(), at: s(899))
        #expect(engine.desired.level == 12)
        #expect(engine.snapshot(at: s(899)).program?.nextLevel == nil)
    }

    /// UC-11 AC4 (S06 C1 K7): "Next" is the next different level; the last run shows the end.
    @Test func nextLevelSkipsEqualSegmentsAndIsNilInTheLastRun() {
        var console = Console()
        var engine = makeEngine(target: program(), autoPause: false, console: &console)  // Rising tide
        engine.start(at: .zero)
        // Segment 17 is 11, segments 18 and 19 are both 12.
        engine.feed(console.stroke(), at: s(770))
        var status = engine.snapshot(at: s(770)).program
        #expect(status?.segment == 17)
        #expect(status?.nextLevel == 12)
        #expect(status?.secondsToNext == 40)
        // Segment 18: no different level follows, so nil although segment 19 is still ahead.
        engine.feed(console.stroke(), at: s(815))
        status = engine.snapshot(at: s(815)).program
        #expect(status?.segment == 18)
        #expect(status?.nextLevel == nil)
        #expect(status?.secondsToNext == nil)
    }

    @Test func changeLevelMovesOffsetWithinBounds() {
        var console = Console()
        var engine = makeEngine(target: program(), console: &console)   // levels 1…12, offset 0…12
        #expect(!engine.canChangeLevel(by: -1))
        engine.changeLevel(by: -1)
        #expect(engine.desired.level == 1)
        #expect(engine.canChangeLevel(by: 1))
        engine.changeLevel(by: 1)
        #expect(engine.desired.level == 2)
        let status = engine.snapshot(at: .zero).program
        #expect(status?.levels.max() == 13)
        #expect(status?.canLevelDown == true)
        for _ in 0..<20 { engine.changeLevel(by: 1) }
        #expect(engine.desired.level == 13)   // segment 0 level 1 + offset 12
        #expect(!engine.canChangeLevel(by: 1))
        #expect(engine.snapshot(at: .zero).program?.canLevelUp == false)
    }

    @Test func consoleLevelShiftsOffsetClamped() {
        var console = Console()
        var engine = makeEngine(target: program(), autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(console.stroke(), at: s(450))
        #expect(engine.desired.level == 7)
        console.level = 20
        console.levelFlag = true
        engine.feed(console.stroke(), at: s(451))
        #expect(engine.snapshot(at: s(451)).level == 19)
        #expect(engine.snapshot(at: s(451)).program?.levels.max() == 24)
    }

    @Test func rangeChangeRecomputesLevels() {
        var console = Console()
        var engine = makeEngine(target: program(peak: 20), autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.changeLevel(by: 2)
        #expect(engine.snapshot(at: .zero).program?.levels.max() == 22)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...16,
                      kind: .motorised, at: s(1))
        // Peak 20 → 16, offset 2 re-clamped to 0.
        #expect(engine.snapshot(at: s(1)).program?.levels.max() == 16)
        #expect(engine.desired.level == 1)
    }

    @Test func programEndsAtDuration() {
        var console = Console()
        var engine = makeEngine(target: program(), autoPause: false, console: &console)
        engine.start(at: .zero)
        engine.feed(console.stroke(), at: s(899))
        #expect(engine.phase == .running)
        #expect(engine.snapshot(at: s(899)).targetRemaining == 1)
        engine.feed(console.stroke(), at: s(905))
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.result?.elapsed == .seconds(900))
    }

    @Test func autoPauseStopsSegments() {
        var console = Console()
        var engine = makeEngine(target: program(), console: &console)
        for t in 1...5 { engine.feed(console.stroke(), at: s(Double(t))) }
        engine.feed(console.reading(), at: s(200))
        #expect(engine.phase == .paused(.auto))
        #expect(engine.snapshot(at: s(200)).program?.segment == 0)   // 14 s workout time
        #expect(engine.snapshot(at: s(200)).program?.remainingSeconds == 886)
    }

    @Test func unknownProgramRowsLikeTimeTarget() {
        var console = Console()
        var engine = makeEngine(target: program(42, minutes: 10), autoPause: false, console: &console)
        #expect(engine.snapshot(at: .zero).program == nil)
        #expect(engine.desired.level == 9)
        engine.changeLevel(by: 1)
        #expect(engine.desired.level == 10)
        engine.start(at: .zero)
        engine.feed(console.stroke(), at: s(601))
        #expect(engine.phase == .ended(.targetReached))
        #expect(engine.result?.elapsed == .seconds(600))
    }
}

/// Race against a saved workout: the level replays the reference and is locked (UC-14 AC5,
/// UC-07 AC4 exception).
struct SessionEngineRaceLevelTests {
    /// Reference levels: 12 from 0:00, 14 from 0:05, 30 (above the range) from 0:10.
    private let schedule = RaceLevelSchedule(reference: [
        WorkoutSample(t: 0, distance: 0, strokes: 0, calories: 0, level: 12),
        WorkoutSample(t: 5, distance: 20, strokes: 2, calories: 1, level: 14),
        WorkoutSample(t: 10, distance: 40, strokes: 4, calories: 2, level: 30),
    ])

    private func raceEngine(kind: RowerKind = .motorised, console: inout Console) -> SessionEngine {
        SessionEngine(target: .distance(meters: 2_000), level: 9, levelRange: 1...24, kind: kind,
                      autoPause: false, reading: console.reading(), at: .zero, raceLevels: schedule)
    }

    @Test func readyCarriesReferenceLevelAtZero() {
        var console = Console()
        let engine = raceEngine(console: &console)
        #expect(engine.phase == .ready)
        #expect(engine.desired == DesiredState(runState: .running, level: 12))
        #expect(engine.snapshot(at: .zero).levelLocked)
        let bytes = RowerCommand(runState: engine.desired.runState, level: engine.desired.level).bytes
        #expect(bytes == [0x20, 0x01, 0x0C, 0x00, 0x2D])
    }

    @Test func levelFollowsWorkoutSecondsNotWallTime() {
        var console = Console()
        var engine = raceEngine(console: &console)
        engine.start(at: .zero)
        engine.feed(console.reading(), at: s(4.9))
        #expect(engine.level == 12)
        engine.feed(console.reading(), at: s(5))
        #expect(engine.level == 14)
        // A 14 s pause does not advance the curve.
        engine.pause(at: s(6))
        engine.feed(console.reading(), at: s(20))
        #expect(engine.level == 14)
        engine.resume(at: s(20))
        engine.feed(console.reading(), at: s(23.9))
        #expect(engine.level == 14)
        // Workout second 10: the reference's 30 is clamped to the range.
        engine.feed(console.reading(), at: s(24))
        #expect(engine.level == 24)
        #expect(engine.desired == DesiredState(runState: .running, level: 24))
    }

    @Test func minusAndPlusAreLocked() {
        var console = Console()
        var engine = raceEngine(console: &console)
        #expect(!engine.canChangeLevel(by: 1))
        #expect(!engine.canChangeLevel(by: -1))
        engine.changeLevel(by: 1)
        engine.changeLevel(by: -3)
        #expect(engine.level == 12)
    }

    @Test func consoleLevelIsNotTakenOver() {
        var console = Console()
        var engine = raceEngine(console: &console)
        engine.start(at: .zero)
        console.level = 3
        console.levelFlag = true
        engine.feed(console.reading(), at: s(1))
        engine.feed(console.reading(), at: s(2))
        #expect(engine.level == 12)
        #expect(engine.desired.level == 12)
    }

    @Test func consolePauseAndEndSendPausedAtCurrentLevel() {
        var console = Console(runState: .running)
        var engine = raceEngine(console: &console)
        engine.start(at: .zero)
        engine.feed(console.reading(), at: s(6))
        console.runState = .paused
        engine.feed(console.reading(), at: s(7))
        #expect(engine.phase == .paused(.console))
        #expect(engine.desired == DesiredState(runState: .paused, level: 14))
        engine.end(at: s(8))
        #expect(engine.desired == DesiredState(runState: .paused, level: 14))
    }

    @Test func manualRowerIsNotLocked() {
        var console = Console()
        var engine = raceEngine(kind: .manual, console: &console)
        #expect(!engine.levelLocked)
        #expect(engine.level == 9)
        #expect(engine.snapshot(at: .zero).levelLocked == false)
        engine.changeLevel(by: 1)
        #expect(engine.level == 10)
    }

    @Test func lockEndsWhenTheKindBecomesManualAfterStart() {
        var console = Console()
        var engine = raceEngine(console: &console)
        engine.start(at: .zero)
        engine.feed(console.reading(), at: s(6))
        #expect(engine.level == 14)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24, kind: .manual, at: s(7))
        #expect(!engine.levelLocked)
        #expect(engine.canChangeLevel(by: 1))
        engine.update(reading: console.reading(), connected: true, levelRange: 1...24, kind: .manual, at: s(12))
        #expect(engine.level == 14)
        engine.changeLevel(by: 1)
        #expect(engine.level == 15)
    }

    /// Device info arriving after the start narrows the range: the reference level is clamped to
    /// it at once, and the lock stays.
    @Test func laterDeviceRangeClampsTheReferenceLevel() {
        var console = Console()
        var engine = raceEngine(console: &console)
        engine.start(at: .zero)
        engine.update(reading: console.reading(), connected: true, levelRange: 1...10, kind: .motorised, at: s(1))
        #expect(engine.level == 10)
        #expect(engine.levelLocked)
        #expect(engine.desired == DesiredState(runState: .running, level: 10))
    }

    @Test func noScheduleKeepsTheChosenLevel() {
        var console = Console()
        var engine = makeEngine(target: .distance(meters: 2_000), level: 9, console: &console)
        #expect(!engine.levelLocked)
        #expect(engine.snapshot(at: .zero).levelLocked == false)
        #expect(engine.desired.level == 9)
        engine.changeLevel(by: 1)
        #expect(engine.level == 10)
    }
}
