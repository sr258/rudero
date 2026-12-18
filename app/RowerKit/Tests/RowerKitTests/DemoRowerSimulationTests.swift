import Testing
@testable import RowerKit

struct DemoRowerSimulationTests {
    /// Runs `seconds` steps through a real `RowerLink`; returns link, ticks and the last time.
    static func run(_ sim: inout DemoRowerSimulation, link: inout RowerLink, seconds: Int,
                    desired: DesiredState, from start: Int = 0) -> [DemoTick] {
        var ticks: [DemoTick] = []
        for i in 1...seconds {
            let tick = sim.step(desired: desired)
            ticks.append(tick)
            for n in tick.notifications { link.receive(n, at: .seconds(start + i)) }
        }
        return ticks
    }

    static let running9 = DesiredState(runState: .running, level: 9)

    @Test func runningAtLevel9() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 60, desired: Self.running9)
        let r = try #require(link.reading)
        let distance = try #require(r.distanceMeters)
        #expect((200...230).contains(distance))
        #expect((22...26).contains(try #require(r.strokeRate)))
        #expect(r.gripHeartRate != nil)
        #expect((try #require(r.calories)) >= 1)
        #expect(link.deviceInfo == nil)   // no info while running
    }

    @Test func pausedFreezesAndSendsDeviceInfo() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 20, desired: Self.running9)
        let before = try #require(link.reading)
        let ticks = Self.run(&sim, link: &link, seconds: 4, desired: DesiredState(runState: .paused, level: 9), from: 20)
        let after = try #require(link.reading)
        #expect(after.distanceMeters == before.distanceMeters)
        #expect(after.calories == before.calories)
        #expect(after.strokeCount == before.strokeCount)
        #expect(after.strokeRate == 0)
        #expect(link.deviceInfo?.kind == .motorised)
        #expect(ticks.allSatisfy { $0.notifications.contains { $0.first == 0x40 } })
    }

    @Test func stoppedResetsCounters() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 30, desired: Self.running9)
        _ = Self.run(&sim, link: &link, seconds: 2, desired: DesiredState(runState: .stopped, level: 9), from: 30)
        let r = try #require(link.reading)
        #expect(r.distanceMeters == 0)
        #expect(r.calories == 0)
        #expect(r.strokeCount == 0)
    }

    @Test func higherLevelIsFaster() throws {
        func distance(level: Int) throws -> Int {
            var sim = DemoRowerSimulation()
            var link = RowerLink()
            _ = Self.run(&sim, link: &link, seconds: 60, desired: DesiredState(runState: .running, level: level))
            return try #require(link.reading?.distanceMeters)
        }
        #expect(try distance(level: 24) > distance(level: 9))
        #expect(try distance(level: 9) > distance(level: 1))
        let pace1 = 500 / DemoRowerSimulation.speed(level: 1)
        let pace24 = 500 / DemoRowerSimulation.speed(level: 24)
        #expect((149...151).contains(pace1))
        #expect((119...121).contains(pace24))
    }

    @Test func heartRateRisesThenSteady() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 2, desired: Self.running9)
        let early = try #require(link.reading?.gripHeartRate)
        _ = Self.run(&sim, link: &link, seconds: 300, desired: Self.running9, from: 2)
        #expect(early < 100)
        #expect(link.reading?.gripHeartRate == 140)
    }

    @Test func deterministic() {
        var a = DemoRowerSimulation(), b = DemoRowerSimulation()
        for _ in 0..<30 {
            #expect(a.step(desired: Self.running9) == b.step(desired: Self.running9))
        }
    }

    @Test func normalSecondIsOneStatusAlternatingVariants() {
        var sim = DemoRowerSimulation()
        let t1 = sim.step(desired: Self.running9)
        let t2 = sim.step(desired: Self.running9)
        #expect(t1.notifications.count == 1 && t1.notifications[0].count == 12 && t1.notifications[0][1] == 0x30)
        #expect(t2.notifications[0][1] == 0x20)
        #expect(t1.notifications[0][9] == 0 && t1.notifications[0][10] == 0)
    }

    // MARK: Scenarios

    @Test func connectionLossSilentFor9Seconds() {
        var sim = DemoRowerSimulation()
        _ = sim.step(desired: Self.running9)
        sim.trigger(.connectionLoss)
        for _ in 0..<9 {
            let t = sim.step(desired: Self.running9)
            #expect(t.linkUp && t.notifications.isEmpty)
        }
        #expect(!sim.step(desired: Self.running9).notifications.isEmpty)
    }

    @Test func disconnectAndReconnectResetsConsoleCounters() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 30, desired: Self.running9)
        let beforeTotal = link.totals.distanceMeters
        sim.trigger(.disconnectAndReconnect)
        var ticks: [DemoTick] = []
        for _ in 0..<5 { ticks.append(sim.step(desired: Self.running9)) }
        #expect(ticks.prefix(4).allSatisfy { !$0.linkUp && $0.notifications.isEmpty })
        #expect(ticks[4].linkUp && !ticks[4].forgetDevice)
        for n in ticks[4].notifications { link.receive(n, at: .seconds(40)) }
        #expect((link.reading?.distanceMeters ?? 99) <= 10)
        #expect(link.totals.distanceMeters >= beforeTotal)
        #expect(link.deviceInfo != nil)   // device info is sent right after reconnect
    }

    @Test func counterResetKeepsTotalsGrowing() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 30, desired: Self.running9)
        let before = link.totals.distanceMeters
        sim.trigger(.counterReset)
        _ = Self.run(&sim, link: &link, seconds: 10, desired: Self.running9, from: 30)
        #expect((link.reading?.distanceMeters ?? 999) <= 40)
        #expect(link.totals.distanceMeters >= before + 30)
    }

    @Test func heartRateLossFor15Seconds() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 5, desired: Self.running9)
        #expect(link.reading?.gripHeartRate != nil)
        sim.trigger(.heartRateLoss)
        _ = Self.run(&sim, link: &link, seconds: 15, desired: Self.running9, from: 5)
        #expect(link.reading?.gripHeartRate == nil)
        _ = Self.run(&sim, link: &link, seconds: 2, desired: Self.running9, from: 20)
        #expect(link.reading?.gripHeartRate != nil)
    }

    @Test func malformedFramesAreSkipped() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 3, desired: Self.running9)
        sim.trigger(.malformedFrames)
        let tick = sim.step(desired: Self.running9)
        #expect(tick.notifications.count == 2)
        #expect(tick.notifications[0].count == 5 + 12)
        for n in tick.notifications { link.receive(n, at: .seconds(4)) }
        #expect(link.reading?.receivedAt == .seconds(4))
        let unknown = link.frameLog.filter { $0.summary.hasPrefix("unknown") }
        #expect(!unknown.isEmpty)
        #expect(link.frameLog.filter { $0.summary.hasPrefix("status") }.count == 4)
    }

    @Test func splitFramesStillParse() throws {
        var split = DemoRowerSimulation(), plain = DemoRowerSimulation()
        var splitLink = RowerLink(), plainLink = RowerLink()
        _ = Self.run(&split, link: &splitLink, seconds: 2, desired: Self.running9)
        _ = Self.run(&plain, link: &plainLink, seconds: 2, desired: Self.running9)
        split.trigger(.splitFrames)
        let ticks = Self.run(&split, link: &splitLink, seconds: 6, desired: Self.running9, from: 2)
        _ = Self.run(&plain, link: &plainLink, seconds: 6, desired: Self.running9, from: 2)
        #expect(ticks.prefix(5).allSatisfy { $0.notifications.count == 2 })
        #expect(ticks[5].notifications.count == 1)
        #expect(splitLink.reading == plainLink.reading)
        #expect(splitLink.frameLog.filter { $0.summary.hasPrefix("status") }.count == 8)
    }

    @Test func mergedFramesStillParse() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 1, desired: DesiredState(runState: .paused, level: 9))
        sim.trigger(.mergedFrames)
        let ticks = Self.run(&sim, link: &link, seconds: 5, desired: DesiredState(runState: .paused, level: 9), from: 1)
        #expect(ticks.allSatisfy { $0.notifications.count == 1 && $0.notifications[0].count == 12 + 9 })
        #expect(link.frameLog.filter { $0.summary.hasPrefix("status") }.count == 6)
        #expect(link.deviceInfo != nil)
    }

    @Test func mergedFramesWhileRunningSendTwoStatuses() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 1, desired: Self.running9)
        sim.trigger(.mergedFrames)
        let ticks = Self.run(&sim, link: &link, seconds: 5, desired: Self.running9, from: 1)
        #expect(ticks.allSatisfy { $0.notifications.count == 1 && $0.notifications[0].count == 24 })
        #expect(link.frameLog.filter { $0.summary.hasPrefix("status") }.count == 11)
        #expect(link.reading?.receivedAt == .seconds(6))
    }

    @Test func reconnectDuringConnectionLossKeepsForgetAndDeviceInfo() throws {
        var sim = DemoRowerSimulation()
        _ = sim.step(desired: Self.running9)
        sim.trigger(.connectionLoss)
        sim.trigger(.manualRower)
        var ticks: [DemoTick] = []
        for _ in 0..<16 { ticks.append(sim.step(desired: Self.running9)) }
        #expect(ticks.prefix(4).allSatisfy { !$0.linkUp })
        #expect(ticks[4].forgetDevice)
        #expect(ticks.dropFirst(5).filter(\.forgetDevice).isEmpty)
        // While running, the manual device info still arrives once after the silence.
        let infos = ticks.flatMap(\.notifications).filter { $0.first == 0x40 }
        #expect(infos.count == 1 && infos[0][2] == 0x56)
    }

    @Test func demoRowerTaskStopsWhenReleased() async throws {
        weak var weakRower: DemoRower?
        do {
            let rower = await DemoRower()
            await rower.start()
            weakRower = rower
        }
        #expect(weakRower == nil)
    }

    @Test func levelChangedAtConsole() throws {
        var sim = DemoRowerSimulation()
        sim.trigger(.levelChangedAtConsole)
        let t = sim.step(desired: DesiredState(runState: .running, level: 9))
        let s = try #require(StatusMessage(bytes: t.notifications[0]))
        #expect(s.modeFlag && s.levelChangedAtConsole && s.consoleRunState == .running)
        #expect(s.consoleLevel == 12)
        // one-shot
        let next = try #require(StatusMessage(bytes: sim.step(desired: Self.running9).notifications[0]))
        #expect(!next.modeFlag && next.consoleLevel == nil)
        // clamped
        var top = DemoRowerSimulation()
        top.trigger(.levelChangedAtConsole)
        let tt = top.step(desired: DesiredState(runState: .running, level: 23))
        #expect(StatusMessage(bytes: tt.notifications[0])?.consoleLevel == 24)
    }

    @Test func consoleStartAndPause() throws {
        var sim = DemoRowerSimulation()
        sim.trigger(.consoleStart)
        let a = try #require(StatusMessage(bytes: sim.step(desired: Self.running9).notifications[0]))
        #expect(a.consoleRunState == .running && !a.levelChangedAtConsole)
        sim.trigger(.consolePause)
        let b = try #require(StatusMessage(bytes: sim.step(desired: Self.running9).notifications[0]))
        #expect(b.consoleRunState == .paused)
    }

    @Test func manualRower() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = Self.run(&sim, link: &link, seconds: 2, desired: DesiredState())
        #expect(link.deviceInfo?.kind == .motorised)
        sim.trigger(.manualRower)
        var ticks: [DemoTick] = []
        for _ in 0..<5 { ticks.append(sim.step(desired: DesiredState())) }
        #expect(ticks.prefix(4).allSatisfy { !$0.linkUp })
        #expect(ticks[4].forgetDevice)
        link.forgetDevice(at: .seconds(7))
        for n in ticks[4].notifications { link.receive(n, at: .seconds(7)) }
        #expect(link.deviceInfo?.kind == .manual)
        // Still manual afterwards, and the forget flag was one-shot.
        let later = sim.step(desired: DesiredState())
        #expect(!later.forgetDevice)
        #expect(later.notifications.contains { $0.first == 0x40 && $0[2] == 0x56 })
    }

    @Test func missingDeviceInfoNeverSendsInfoAgain() throws {
        var sim = DemoRowerSimulation()
        sim.trigger(.missingDeviceInfo)
        var ticks: [DemoTick] = []
        for _ in 0..<12 { ticks.append(sim.step(desired: DesiredState())) }
        #expect(ticks.prefix(4).allSatisfy { !$0.linkUp })
        #expect(ticks[4].forgetDevice)
        #expect(ticks.flatMap(\.notifications).allSatisfy { $0.first != 0x40 })
        var link = RowerLink()
        for n in ticks.flatMap(\.notifications) { link.receive(n, at: .seconds(1)) }
        #expect(link.deviceInfo == nil)
        #expect(link.effectiveInfo == .fallback)
    }

    @Test func everyScenarioProducesValidFramesAfterwards() throws {
        for scenario in DemoScenario.allCases {
            var sim = DemoRowerSimulation()
            var link = RowerLink()
            _ = Self.run(&sim, link: &link, seconds: 3, desired: Self.running9)
            sim.trigger(scenario)
            _ = Self.run(&sim, link: &link, seconds: 30, desired: Self.running9, from: 3)
            #expect(link.reading?.receivedAt == .seconds(33), "\(scenario)")
        }
    }
}

@RowerActor
struct DemoRowerTests {
    @Test func connectsAndFollowsScenarios() throws {
        let rower = DemoRower()
        rower.start()
        #expect(rower.connection == .connecting(name: "Demo rower"))
        rower.desired = DesiredState(runState: .running, level: 9)
        rower.advance(at: .seconds(1))
        #expect(rower.connection == .connected(name: "Demo rower"))
        #expect(rower.reading != nil)
        #expect(rower.lastCommand == [0x20, 0x01, 0x09, 0x00, 0x2A])

        // Connection loss: 9 s silence; the watchdog shows reconnecting after the 6 s grace,
        // then recovers (S11c Decisions 1 and 4). Last frame at 1 s.
        rower.trigger(.connectionLoss)
        var states: [ConnectionState] = []
        for t in 2...11 {
            rower.advance(at: .seconds(t))
            states.append(rower.connection)
        }
        #expect(states[0...4].allSatisfy { $0 == .connected(name: "Demo rower") })  // 2...6 s
        #expect(states[5...8].allSatisfy { $0 == .reconnecting(name: "Demo rower") })  // 7...10 s
        #expect(states[9] == .connected(name: "Demo rower"))  // 11 s

        // Disconnect for 4 s: within the grace, so it stays connected (S11c Decision 2).
        rower.trigger(.disconnectAndReconnect)
        for t in 12...15 {
            rower.advance(at: .seconds(t))
            #expect(rower.connection == .connected(name: "Demo rower"))
        }
        rower.advance(at: .seconds(16))
        #expect(rower.connection == .connected(name: "Demo rower"))

        rower.trigger(.manualRower)
        for t in 17...21 { rower.advance(at: .seconds(t)) }
        #expect(rower.deviceInfo?.kind == .manual)
        rower.stop()
    }
}

struct DemoRowerRestingTests {
    @Test func runningWhileRestingFreezesCountersAndStrokeRate() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        _ = DemoRowerSimulationTests.run(&sim, link: &link, seconds: 20, desired: DemoRowerSimulationTests.running9)
        let before = try #require(link.reading)
        for i in 1...10 {
            let tick = sim.step(desired: DemoRowerSimulationTests.running9, resting: true)
            for n in tick.notifications { link.receive(n, at: .seconds(20 + i)) }
            let r = try #require(link.reading)
            if r.strokeRate != nil { #expect(r.strokeRate == 0) }
        }
        let after = try #require(link.reading)
        #expect(after.distanceMeters == before.distanceMeters)
        #expect(after.strokeCount == before.strokeCount)
        #expect(after.calories == before.calories)
        #expect(after.strokeRate == 0)
    }
}

/// UC-04 AC1 / UC-08 AC1 end to end: the real engine drives the simulation through the real
/// parser; with `resting` following the user pause, the demo does not resume by itself.
struct DemoRowerUserPauseTests {
    @Test func userPauseStaysPausedUntilResume() throws {
        var sim = DemoRowerSimulation()
        var link = RowerLink()
        var engine = SessionEngine(target: nil, level: 9, levelRange: 1...24, kind: .motorised,
                                   autoPause: true, reading: nil, at: .zero)
        var second = 0
        func tick() {
            second += 1
            let at = Duration.seconds(second)
            let t = sim.step(desired: engine.desired, resting: engine.phase == .paused(.user))
            for n in t.notifications { link.receive(n, at: at) }
            engine.update(reading: link.reading, connected: true, levelRange: 1...24, kind: .motorised, at: at)
        }
        tick()
        engine.start(at: .seconds(second))
        for _ in 0..<20 { tick() }
        #expect(engine.phase == .running)

        engine.pause(at: .seconds(second))
        #expect(engine.desired.runState == .running)
        let strokes = engine.snapshot(at: .seconds(second)).strokes
        for _ in 0..<30 {
            tick()
            #expect(engine.phase == .paused(.user))
        }
        #expect(engine.snapshot(at: .seconds(second)).strokes == strokes)

        engine.resume(at: .seconds(second))
        for _ in 0..<10 {
            tick()
            #expect(engine.phase == .running)
        }
        #expect(engine.snapshot(at: .seconds(second)).strokes > strokes)
    }
}
