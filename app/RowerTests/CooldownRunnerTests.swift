import Foundation
import SwiftData
import Testing
import RowerKit
@testable import Rower

/// Runner rules around "Target reached" and the cooldown (S09e T3, UC-08 AC8): the device
/// command table, the offer's level, and the live model's − / + rules.
struct CooldownRulesTests {
    static func summary(target: SessionTarget? = .distance(meters: 2_000)) -> WorkoutSummary {
        WorkoutSummary(id: UUID(), startDate: .now, target: target, targetReached: true,
                       elapsed: .seconds(480), distanceMeters: 2_000, strokes: 200, calories: 120,
                       averagePace: .seconds(120), averageSPM: 25, maxSPM: 28, averageHR: nil, maxHR: nil)
    }

    static func offer(endLevel: Int = 10, last: Int? = 5, kind: RowerKind = .motorised,
                      target: SessionTarget? = .distance(meters: 2_000)) -> CooldownOffer {
        CooldownOffer(summary: summary(target: target), endLevel: endLevel, lastCooldownLevel: last,
                      range: 1...24, kind: kind)
    }

    /// The command table of the plan: end level 10, cooldown level 5.
    @Test func commandTable() {
        let offer = Self.offer()
        // "Target reached" (waiting, also Finish from here): paused at the end level.
        #expect(CooldownCommand.state(offer: offer, cooldown: nil, engine: nil)
                == DesiredState(runState: .paused, level: 10))
        // Cool down tapped (waiting for stroke, running): running at the cooldown level.
        var cooldown = CooldownSession(level: offer.level, range: offer.bounds, kind: .motorised, at: .zero)
        #expect(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)
                == DesiredState(runState: .running, level: 5))
        // − / + during the cooldown: running at the new level.
        cooldown.changeLevel(by: 1)
        #expect(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)
                == DesiredState(runState: .running, level: 6))
        // Cooldown ended: paused at the cooldown level.
        cooldown.changeLevel(by: -1)
        cooldown.finish(at: .seconds(5))
        #expect(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)
                == DesiredState(runState: .paused, level: 5))
        // Without offer and cooldown: nothing to override.
        #expect(CooldownCommand.state(offer: nil, cooldown: nil, engine: nil) == nil)
    }

    /// The bytes of the plan's command table (protocol §5 checksum): no row changes anything
    /// but run state and level.
    @Test func commandTableBytes() {
        func bytes(_ state: DesiredState?) -> [UInt8]? {
            state.map { RowerCommand(runState: $0.runState, level: $0.level).bytes }
        }
        let offer = Self.offer()
        #expect(bytes(CooldownCommand.state(offer: offer, cooldown: nil, engine: nil)) == [0x20, 0x02, 0x0A, 0x00, 0x2C])
        var cooldown = CooldownSession(level: offer.level, range: offer.bounds, kind: .motorised, at: .zero)
        #expect(bytes(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)) == [0x20, 0x01, 0x05, 0x00, 0x26])
        cooldown.changeLevel(by: 1)
        #expect(bytes(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)) == [0x20, 0x01, 0x06, 0x00, 0x27])
        cooldown.changeLevel(by: -1)
        cooldown.finish(at: .seconds(5))
        #expect(bytes(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)) == [0x20, 0x02, 0x05, 0x00, 0x27])
    }

    /// Back to Home: the motor stays at the cooldown level after a cooldown, else the last level.
    @Test func homeLevel() {
        #expect(CooldownCommand.homeLevel(lastCooldownLevel: 5, lastLevel: 10) == 5)
        #expect(CooldownCommand.homeLevel(lastCooldownLevel: nil, lastLevel: 10) == 10)
    }

    @Test func offerTitleLevelAndBounds() {
        let fresh = Self.offer(endLevel: 10, last: nil)
        #expect(fresh.title == .targetReached)
        #expect(fresh.level == 5)
        #expect(fresh.bounds == 1...9)
        #expect(Self.offer(endLevel: 10, last: 12).level == 9)
        #expect(Self.offer(target: .intervals(IntervalWorkout.presets[0])).title == .workoutComplete)
    }

    @Test func offerLevelChangesStayInBounds() {
        var offer = Self.offer(endLevel: 3, last: 2)
        #expect(offer.bounds == 1...2)
        offer.changeLevel(by: 1)
        #expect(offer.level == 2)
        offer.changeLevel(by: -1)
        offer.changeLevel(by: -1)
        #expect(offer.level == 1)
        var manual = Self.offer(kind: .manual)
        manual.changeLevel(by: 1)
        #expect(manual.level == 10)
    }

    /// Manual rower (Decision 6): no level choice; the cooldown commands carry the session level.
    @Test func manualRowerKeepsTheSessionLevel() {
        let offer = Self.offer(endLevel: 10, last: 3, kind: .manual)
        #expect(offer.level == 10 && offer.bounds == 10...10)
        var cooldown = CooldownSession(level: offer.level, range: offer.bounds, kind: .manual, at: .zero)
        #expect(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)
                == DesiredState(runState: .running, level: 10))
        cooldown.finish(at: .seconds(5))
        #expect(CooldownCommand.state(offer: nil, cooldown: cooldown, engine: nil)
                == DesiredState(runState: .paused, level: 10))
    }

    @Test func offerSnapshotShowsTheFrozenResult() {
        let snapshot = Self.offer().snapshot
        #expect(snapshot.phase == .ended(.targetReached))
        #expect(snapshot.distanceMeters == 2_000)
        #expect(snapshot.elapsed == .seconds(480))
        #expect(snapshot.level == 5)
    }

    /// Live model − / +: cooldown bounds, no level on a manual rower (Decisions 4, 6).
    @MainActor @Test func liveModelLevelRulesWithCooldown() {
        let snapshot = Self.offer().snapshot
        var model = LiveModel(snapshot: snapshot)
        model.cooldown = .offer(title: .targetReached, result: Self.summary(), level: 9, bounds: 1...9, endLevel: 10)
        #expect(model.canLevelDown)
        #expect(!model.canLevelUp)
        model.cooldown = .active(snapshot: snapshot, bounds: 5...9)
        #expect(!model.canLevelDown)
        #expect(model.canLevelUp)
        model.kind = .manual
        #expect(!model.canLevelDown && !model.canLevelUp)
        #expect(!LiveCooldown.showsLevel(kind: .manual))
        #expect(LiveCooldown.showsLevel(kind: .motorised))
    }
}

/// `SessionController` with the demo rower, an in-memory store and an injected clock: offer,
/// Finish, Cool down, level memory, checkpoints, the 10 s end and recovery (UC-08 AC8,
/// UC-06 AC3, UC-16 AC3).
@MainActor
struct CooldownRunnerTests {
    let suite: String
    let defaults: UserDefaults
    let deviceManager: DeviceManager
    let store = WorkoutStore(inMemory: true)
    let clock = TestClock()
    let controller: SessionController

    init() {
        suite = "CooldownRunnerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: SessionController.autoPauseKey)
        deviceManager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor())
        let clock = clock
        controller = SessionController(deviceManager: deviceManager, store: store, defaultsSuite: suite,
                                       clock: { clock.now })
        controller.playTargetSound = {}
        controller.recordsDemoSessions = true
    }

    /// "Target reached" holds the summary and keeps the console paused at the end level;
    /// Finish publishes it without a cooldown and remembers no cooldown level.
    @Test func finishWithoutCooldown() async throws {
        try await reachTarget()
        defer { stop() }
        #expect(controller.summary == nil)
        #expect(controller.engine == nil)
        #expect(deviceManager.sessionActive)
        guard case .offer(let title, let result, let level, let bounds, _) = controller.cooldown else {
            Issue.record("No offer")
            return
        }
        #expect(title == .targetReached)
        #expect(level == 4 && bounds == 1...8)
        #expect(result.targetReached)
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 9))
        #expect(try await stored().map(\.status) == [.ended])

        controller.changeCooldownLevel(by: 1)
        await controller.settled()
        #expect(controller.cooldown?.level == 5)
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 9))

        controller.finish()
        await controller.settled()
        #expect(controller.cooldown == nil)
        #expect(controller.summary?.targetReached == true)
        #expect(controller.summary?.cooldown == nil)
        #expect(defaults.object(forKey: SessionController.cooldownLastLevelKey) == nil)
        #expect(defaults.object(forKey: SessionController.lastLevelKey) == nil)
        controller.save()
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 9))
        #expect(try await stored().first?.summary.cooldown == nil)
    }

    /// Cool down: running at the cooldown level, the level is remembered (not the general last
    /// level), checkpoints carry the cooldown, recovery returns it, and 10 s without a stroke
    /// end it at the last stroke.
    @Test func coolDownRecordsAndEndsAfterTenIdleSeconds() async throws {
        try await reachTarget()
        defer { stop() }
        clock.now = .seconds(13)
        controller.coolDown()
        await controller.settled()
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .running, level: 4))
        #expect(defaults.integer(forKey: SessionController.cooldownLastLevelKey) == 4)
        controller.changeCooldownLevel(by: 1)
        await controller.settled()
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .running, level: 5))
        #expect(defaults.integer(forKey: SessionController.cooldownLastLevelKey) == 5)
        #expect(defaults.object(forKey: SessionController.lastLevelKey) == nil)
        #expect(controller.summary == nil)

        // The first stroke starts the clock at 13 s, a later one comes at 21 s.
        try await waitUntil { activePhase == .running }
        let strokes = activeStrokes
        clock.now = .seconds(21)
        try await waitUntil { activeStrokes > strokes }
        // 10 s after the "Target reached" checkpoint: a checkpoint with the cooldown so far.
        clock.now = .seconds(22)
        controller.update()
        let checkpointed = try #require(try await stored().first)
        #expect(checkpointed.status == .ended)
        let partial = try #require(checkpointed.summary.cooldown)
        #expect(partial.elapsed >= .seconds(8))
        #expect(partial.strokes > 0)
        #expect(!(try WorkoutSampleCodec.decode(try #require(checkpointed.cooldownSamplesData))).isEmpty)

        // UC-16 AC3: a relaunch recovers the workout with the cooldown recorded so far.
        let other = SessionController(
            deviceManager: DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor()),
            store: store, defaultsSuite: suite, clock: { .zero })
        other.recoverOnLaunch()
        await other.settled()
        #expect(other.summary?.cooldown == partial)
        #expect(!other.cooldownSamples.isEmpty)

        // No stroke for 10 s: ends at the last stroke (21 s, or 22 s when one came meanwhile).
        clock.now = .seconds(60)
        controller.update()
        await controller.settled()
        #expect(controller.cooldown == nil)
        let cooldown = try #require(controller.summary?.cooldown)
        #expect([Duration.seconds(8), .seconds(9)].contains(cooldown.elapsed))
        let seconds = Int(cooldown.elapsed.components.seconds)
        #expect(controller.cooldownSamples.map(\.t) == Array(1...seconds))
        #expect(controller.cooldownSamples.allSatisfy { $0.level == 5 })
        await deviceManager.settled()
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 5))
        let saved = try #require(try await stored().first)
        #expect(saved.summary.cooldown == cooldown)
        #expect(try WorkoutSampleCodec.decode(try #require(saved.cooldownSamplesData)).count == seconds)
        // The result stays frozen.
        #expect(saved.summary.elapsed == .seconds(12))

        controller.save()
        await deviceManager.settled()
        // Home keeps the motor at the cooldown level; the next session starts at the last level.
        #expect(deviceManager.device.desired == DesiredState(runState: .paused, level: 5))
        #expect(defaults.object(forKey: SessionController.lastLevelKey) == nil)
    }

    /// Finish before the first stroke leaves no cooldown, but the level is remembered.
    @Test func finishBeforeFirstStrokeLeavesNoCooldown() async throws {
        try await reachTarget()
        defer { stop() }
        controller.coolDown()
        controller.finish()
        await controller.settled()
        #expect(controller.summary?.cooldown == nil)
        #expect(controller.cooldownSamples.isEmpty)
        #expect(defaults.integer(forKey: SessionController.cooldownLastLevelKey) == 4)
        #expect(try await stored().first?.summary.cooldown == nil)
    }

    /// A manual End offers no cooldown: the summary shows at once.
    @Test func manualEndOffersNoCooldown() async throws {
        try await connectDemo()
        defer { stop() }
        controller.begin(target: .time(seconds: 600))
        controller.start()
        await controller.settled()
        clock.now = .seconds(15)
        controller.end()
        await controller.settled()
        #expect(controller.cooldown == nil)
        #expect(controller.summary?.targetReached == false)
    }

    // MARK: - Helpers

    private var activeSnapshot: SessionSnapshot? {
        if case .active(let snapshot, _) = controller.cooldown { return snapshot }
        return nil
    }

    private var activePhase: SessionPhase? { activeSnapshot?.phase }
    private var activeStrokes: Int { activeSnapshot?.strokes ?? 0 }

    /// A 12 s time target, reached at 12 s with the general last level (9).
    private func reachTarget() async throws {
        try await connectDemo()
        controller.begin(target: .time(seconds: 12))
        controller.start()
        await controller.settled()
        #expect(controller.engine?.phase == .running)
        clock.now = .seconds(12)
        controller.update()
        await controller.storeIdle()
        await deviceManager.settled()
        #expect(controller.hasCooldown)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            await deviceManager.settled()
            await controller.settled()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("Condition not met")
    }

    private func stored() async throws -> [Workout] {
        await controller.storeIdle()
        return try ModelContext(await store.container()).fetch(FetchDescriptor<Workout>())
    }

    private func connectDemo() async throws {
        deviceManager.startDemo()
        deviceManager.scenePhaseChanged(.active)
        for _ in 0..<40 {
            await deviceManager.settled()
            if case .connected = deviceManager.device.connection { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("Demo rower did not connect")
    }

    private func stop() {
        controller.cancel()
        controller.finish()
        controller.finishDemo()
        deviceManager.scenePhaseChanged(.background)
    }
}
