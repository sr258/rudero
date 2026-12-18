import RowerKit
import Testing
@testable import Rower

@MainActor struct PiPContentTests {
    private let slots: [LiveMetric] = [.time, .pace, .heartRate]
    private let manual = DeviceInfo(isMetric: true, kind: .manual, typeCode: 0x56, levelRange: 1...24)

    private func make(_ snapshot: SessionSnapshot, hero: LiveMetric = .distance, selection: [LiveMetric]? = nil,
                      ghost: GhostStatus? = nil, cooldown: LiveCooldown? = nil,
                      info: DeviceInfo = .fallback) -> PiPContent {
        PiPContent.make(snapshot: snapshot, hero: hero, secondary: selection ?? slots, cooldown: cooldown,
                        ghost: ghost, deviceInfo: info)
    }

    private let target = SessionTarget.distance(meters: 5_000)

    @Test func runningDistanceTarget() {
        let c = make(Fixtures.snapshot(target: target, progress: 0.496, remaining: 2_520))
        #expect(c.mode == .live)
        #expect(c.hero.metric == .distance)
        #expect(c.hero.text == LiveMetric.formatCount(2_480))
        #expect(c.secondary.map(\.metric) == [.time, .pace, .heartRate])
        #expect(c.secondary.map(\.text) == ["12:34", "2:05", "132"])
        #expect(c.progress == PiPProgress(fraction: 0.496, leading: "",
                                          trailing: "\(LiveMetric.formatCount(2_520)) m left", tint: .normal))
        #expect(c.program == nil)
        #expect(c.level == PiPLevel(current: 9, range: 1...24))
    }

    @Test func zoneOnHeartRateValues() {
        let snap = Fixtures.snapshot(heartRate: 156)
        func zones(_ c: PiPContent) -> [Int?] { [c.hero.zone] + c.secondary.map(\.zone) }
        let secondary = PiPContent.make(snapshot: snap, hero: .distance, secondary: slots, cooldown: nil, ghost: nil,
                                        deviceInfo: .fallback, heartRateZone: 4)
        #expect(zones(secondary) == [nil, nil, nil, 4])
        let hero = PiPContent.make(snapshot: snap, hero: .heartRate, secondary: slots, cooldown: nil, ghost: nil,
                                   deviceInfo: .fallback, heartRateZone: 4)
        #expect(zones(hero) == [4, nil, nil, nil])
        #expect(zones(make(snap, hero: .heartRate)) == [nil, nil, nil, nil])
        let none = PiPContent.make(snapshot: Fixtures.snapshot(heartRate: nil), hero: .heartRate, secondary: slots,
                                   cooldown: nil, ghost: nil, deviceInfo: .fallback, heartRateZone: 4)
        #expect(none.hero.zone == nil)
    }

    @Test func zoneInCooldown() {
        let model = Fixtures.cooldownActive()
        let c = PiPContent.make(snapshot: Fixtures.snapshot(heartRate: 120), hero: .distance, secondary: slots,
                                cooldown: model.cooldown, ghost: nil, deviceInfo: .fallback, heartRateZone: 2)
        #expect(c.mode == .cooldown)
        #expect(c.secondary.map(\.zone) == [nil, nil, 2])
    }

    @Test func slotsNeverRepeatTheHero() {
        let c = make(Fixtures.snapshot(), hero: .time)
        #expect(c.hero.metric == .time)
        #expect(!c.secondary.map(\.metric).contains(.time))
        #expect(Set(c.secondary.map(\.metric)).count == 3)
        #expect(c.secondary.map(\.metric) == LiveMetric.compactSlots(hero: .time, selection: slots))
    }

    @Test func pausedModes() {
        for phase: SessionPhase in [.ready, .paused(.user), .paused(.connection), .paused(.auto), .paused(.console)] {
            let c = make(Fixtures.snapshot(phase: phase))
            #expect(c.mode == .paused(phase))
            #expect(LiveView.phaseText(phase) != nil)
        }
        #expect(make(Fixtures.snapshot(phase: .running)).mode == .live)
    }

    @Test func justRowHasNoBar() {
        let c = make(Fixtures.snapshot())
        #expect(c.progress == nil && c.program == nil)
        #expect(c.level != nil)
    }

    @Test func intervalProgress() {
        let work = make(Fixtures.intervalSnapshot(Fixtures.intervalWork), hero: .time)
        #expect(work.progress == PiPProgress(fraction: 18.0 / 60, leading: "Work 3/8", trailing: "0:42 left",
                                             tint: .intervalWork))
        let rest = make(Fixtures.intervalSnapshot(Fixtures.intervalRestCountdown), hero: .time)
        #expect(rest.progress?.tint == .intervalRest)
        #expect(rest.progress?.leading == "Rest 3/8")
        let metres = make(Fixtures.intervalSnapshot(Fixtures.intervalLastWork), hero: .time)
        #expect(metres.progress?.trailing == "180 m left")
    }

    @Test func intervalTextsAreShared() {
        #expect(IntervalProgressView.repetitionText(Fixtures.intervalWork) == "3/8")
        #expect(IntervalProgressView.remainingText(Fixtures.intervalWork) == "0:42")
        #expect(IntervalProgressView.remainingText(Fixtures.intervalLastWork) == "180")
    }

    @Test func ghostAheadAndBehind() {
        let ahead = make(Fixtures.ghostSnapshot(own: 0.45), ghost: Fixtures.ghostStatus(lead: 12, own: 0.45, ghost: 0.4))
        #expect(ahead.progress?.tint == .ahead)
        #expect(ahead.progress?.trailing == "+12 m ahead")
        #expect(ahead.progress?.leading == TargetBars.metersText(2_000))
        #expect(ahead.progress?.fraction == 0.45)
        let behind = make(Fixtures.ghostSnapshot(own: 0.4), ghost: Fixtures.ghostStatus(lead: -8, own: 0.4, ghost: 0.44))
        #expect(behind.progress?.tint == .behind)
        #expect(behind.progress?.trailing == "\u{2212}8 m behind")
        let level = make(Fixtures.ghostSnapshot(own: 0.4), ghost: Fixtures.ghostStatus(lead: 0, own: 0.4, ghost: 0.4))
        #expect(level.progress?.tint == .normal)
        #expect(level.progress?.trailing == "0 m")
    }

    @Test func programProfileAndText() {
        let c = make(Fixtures.programSnapshot(Fixtures.programStatus), hero: .time)
        #expect(c.progress == nil)
        let program = try! #require(c.program)
        #expect(program.levels == Fixtures.programStatus.levels)
        #expect(program.range == 1...24)
        #expect(abs(program.position - Fixtures.programPosition(Fixtures.programStatus)) < 0.05)
        #expect(program.text == "Level 5 \u{2192} 7 in 0:23 \u{00B7} 7:53 left")
        let last = make(Fixtures.programSnapshot(Fixtures.programLastSegment), hero: .time)
        #expect(last.program?.text.hasSuffix("0:23 left") == true)
        #expect(last.program?.text.contains("\u{2192}") == false)
    }

    /// The cursor uses the same elapsed seconds as the live screen, fractions included.
    @Test func programPositionUsesFractionalElapsed() throws {
        var snapshot = Fixtures.programSnapshot(Fixtures.programStatus)
        snapshot.elapsed += .milliseconds(700)
        guard case .program(let run) = snapshot.target else { Issue.record("no program"); return }
        let program = try #require(make(snapshot, hero: .time).program)
        #expect(program.position == run.position(elapsedSeconds: snapshot.elapsed / .seconds(1)))
    }

    @Test func manualRowerHasNoLevel() {
        #expect(make(Fixtures.snapshot(target: target, progress: 0.5, remaining: 100), info: manual).level == nil)
        #expect(make(Fixtures.snapshot(), info: manual).level == nil)
    }

    @Test func targetReachedIsFinished() {
        let model = Fixtures.cooldownOffer()
        let c = make(model.snapshot, cooldown: model.cooldown)
        #expect(c.mode == .finished(.targetReached))
        #expect(c.hero.metric == .time)
        #expect(c.hero.text == "7:52")
        #expect(c.secondary.isEmpty)
        #expect(c.level == nil && c.progress == nil && c.program == nil)
        let time = Fixtures.cooldownOffer(target: .time(seconds: 600))
        let t = make(time.snapshot, cooldown: time.cooldown)
        #expect(t.hero.metric == .distance)
        let done = Fixtures.cooldownOffer(target: .intervals(Fixtures.timedIntervals))
        #expect(make(done.snapshot, cooldown: done.cooldown).mode == .finished(.workoutComplete))
    }

    @Test func cooldownShowsItsLevelAndNoBar() {
        let model = Fixtures.cooldownActive()
        let c = make(model.snapshot, hero: .distance, cooldown: model.cooldown)
        #expect(c.mode == .cooldown)
        #expect(c.hero.metric == .time && c.hero.text == "1:23")
        #expect(c.secondary.map(\.metric) == [.distance, .strokes, .heartRate])
        #expect(c.progress == nil && c.program == nil)
        #expect(c.level == PiPLevel(current: 5, range: 1...24))
        let m = Fixtures.cooldownActive(kind: .manual)
        #expect(make(m.snapshot, cooldown: m.cooldown, info: manual).level == nil)
        // A waiting cooldown stays a cooldown, not "paused".
        let waiting = Fixtures.cooldownActive(waiting: true)
        #expect(make(waiting.snapshot, cooldown: waiting.cooldown).mode == .cooldown)
    }

    @Test func levelFraction() {
        #expect(PiPLevel(current: 1, range: 1...24).fraction == 0)
        #expect(PiPLevel(current: 24, range: 1...24).fraction == 1)
        #expect(abs(PiPLevel(current: 9, range: 1...17).fraction - 0.5) < 0.001)
        #expect(PiPLevel(current: 5, range: 5...5).fraction == 0)
        #expect(PiPLevel(current: 30, range: 1...24).fraction == 1)
    }

    @Test func caloriesUnitFollowsTheSource() {
        var snapshot = Fixtures.snapshot()
        snapshot.calorieSource = .estimate
        snapshot.estimatedCalories = 80
        let c = make(snapshot, hero: .calories)
        #expect(c.hero.isEstimate)
        #expect(PiPContentView.unit(c.hero) != nil)
    }
}
