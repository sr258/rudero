import Foundation
import os
import SwiftData
import Testing
import RowerKit
@testable import Rower

/// Session time driven by the test; read by the session on `RowerActor`.
final class TestClock: Sendable {
    private let value = OSAllocatedUnfairLock(initialState: Duration.zero)
    var now: Duration {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
}

/// Recording, checkpoints, save/discard and recovery of `SessionController` with an in-memory
/// store and an injected clock (S04 Decisions 12–14; UC-16 AC3, UC-04 AC3). The demo rower
/// provides the connection (real time, about 1 s); auto-pause is off so only the test's clock
/// drives the phases.
@MainActor
struct SessionRecordingTests {
    let defaults: UserDefaults
    let deviceManager: DeviceManager
    let store = WorkoutStore(inMemory: true)
    let clock = TestClock()
    let controller: SessionController

    init() {
        let suite = "SessionRecordingTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: SessionController.autoPauseKey)
        deviceManager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor())
        let clock = clock
        controller = SessionController(deviceManager: deviceManager, store: store, defaultsSuite: suite,
                                       clock: { clock.now })
        controller.recordsDemoSessions = true
    }

    @Test func checkpointsEveryTenSecondsAndOnPause() async throws {
        try await startRunning()
        defer { stop() }
        // Created at the first *running*.
        #expect(try await stored().map(\.status) == [.recording])
        #expect(try await stored().first?.elapsedSeconds == 0)

        try await advance(to: 5)
        #expect(try await stored().first?.elapsedSeconds == 0)
        try await advance(to: 10)
        #expect(try await stored().first?.elapsedSeconds == 10)

        clock.now = .seconds(12)
        controller.pause()
        #expect(try await stored().first?.elapsedSeconds == 12)

        clock.now = .seconds(13)
        controller.resume()
        await controller.settled()
        try await advance(to: 20)   // 8 s since the last checkpoint (elapsed 19)
        #expect(try await stored().first?.elapsedSeconds == 12)
        try await advance(to: 22)
        let workout = try #require(try await stored().first)
        #expect(workout.elapsedSeconds == 21)
        let samples = try WorkoutSampleCodec.decode(try #require(workout.samplesData))
        #expect(samples.map(\.t) == Array(1...21))   // one sample per second, gaps filled (I-05)
    }

    @Test func endThenSave() async throws {
        try await startRunning()
        defer { stop() }
        clock.now = .seconds(15)
        controller.end()
        await controller.settled()
        #expect(controller.engine == nil)
        #expect(controller.summary?.elapsed == .seconds(15))
        #expect(!controller.isUnsavedDemo)
        #expect(try await stored().map(\.status) == [.ended])
        #expect(try await stored().first?.summary == controller.summary)

        controller.save()
        await controller.settled()
        #expect(controller.summary == nil)
        #expect(try await stored().map(\.status) == [.saved])
        #expect(await store.savedSummaries(filter: .justRow).count == 1)
    }

    @Test func discardDeletes() async throws {
        try await startRunning()
        defer { stop() }
        clock.now = .seconds(15)
        controller.end()
        #expect(try await stored().count == 1)
        controller.discard()
        await controller.settled()
        #expect(controller.summary == nil)
        #expect(try await stored().isEmpty)
    }

    /// UC-08 AC5: under 10 s the record is discarded.
    @Test func shortSessionLeavesNothing() async throws {
        try await startRunning()
        defer { stop() }
        clock.now = .seconds(5)
        controller.end()
        await controller.settled()
        #expect(controller.summary == nil)
        #expect(try await stored().isEmpty)
    }

    @Test func cancelInReadyLeavesNothing() async throws {
        try await connectDemo()
        defer { stop() }
        controller.begin(target: nil)
        try await advance(to: 30)
        controller.cancel()
        #expect(try await stored().isEmpty)
    }

    /// UC-04 AC3: demo sessions are not stored (without `-saveDemoSessions`).
    @Test func demoSessionLeavesNothing() async throws {
        controller.recordsDemoSessions = false
        try await startRunning()
        defer { stop() }
        try await advance(to: 25)
        clock.now = .seconds(30)
        controller.end()
        await controller.settled()
        #expect(controller.summary != nil)
        #expect(controller.isUnsavedDemo)
        #expect(try await stored().isEmpty)
        controller.finishDemo()
        await controller.settled()
        #expect(controller.summary == nil)
        #expect(try await stored().isEmpty)
    }

    /// UC-22 AC7 / UC-16 AC4: Save on the summary writes to Health once; an unsaved demo never.
    @Test(arguments: [true, false])
    func summarySaveWritesToHealthUnlessUnsavedDemo(recordsDemo: Bool) async throws {
        let writer = FakeHealthWriter(status: .authorized)
        defaults.set(true, forKey: HealthSync.enabledKey)
        let health = HealthSync(writer: writer, defaults: defaults)
        store.health = health
        await health.start()
        controller.recordsDemoSessions = recordsDemo
        try await startRunning()
        defer { stop() }
        try await advance(to: 25)
        clock.now = .seconds(30)
        controller.end()
        controller.save()
        _ = try await stored()
        await health.idle()
        #expect(writer.writes.count == (recordsDemo ? 1 : 0))
        #expect(writer.deletes.isEmpty)
    }

    @Test func backgroundWritesCheckpoint() async throws {
        try await startRunning()
        defer { stop() }
        try await advance(to: 4)
        #expect(try await stored().first?.elapsedSeconds == 0)
        controller.enteredBackground()
        #expect(try await stored().first?.elapsedSeconds == 4)
        #expect(try await stored().first?.status == .recording)
    }

    @Test func inactiveWritesCheckpoint() async throws {
        try await startRunning()
        defer { stop() }
        try await advance(to: 4)
        controller.becameInactive()
        #expect(try await stored().first?.elapsedSeconds == 4)
        // `.background` right after does not write a second time.
        clock.now = .seconds(5)
        controller.update()
        controller.enteredBackground()
        #expect(try await stored().first?.elapsedSeconds == 4)
        // Later than 2 s it does.
        clock.now = .seconds(7)
        controller.update()
        controller.enteredBackground()
        #expect(try await stored().first?.elapsedSeconds == 7)
    }

    /// A checkpoint still queued when the app goes to the background must not overwrite the
    /// newer background checkpoint.
    @Test func queuedCheckpointDoesNotOverwriteBackground() async throws {
        try await startRunning()
        defer { stop() }
        await controller.storeIdle()
        clock.now = .seconds(10)
        controller.update()          // queues the 10 s checkpoint
        clock.now = .seconds(11)
        controller.update()
        controller.enteredBackground()
        #expect(try await stored().first?.elapsedSeconds == 11)
    }

    @Test func recoveryShowsNewestUnsavedWorkout() async throws {
        let summary = makeSummary(target: .distance(meters: 2_000), elapsed: 40)
        let samples = (1...40).map { WorkoutSample(t: $0, distance: $0 * 4, strokes: 0, calories: 0) }
        await store.checkpoint(summary: summary, samplesData: try WorkoutSampleCodec.encode(samples),
                               status: .recording)
        controller.recoverOnLaunch()
        await controller.settled()
        #expect(controller.summary == summary)
        #expect(controller.recovered)
        #expect(controller.samples == samples)
        // A session cannot start while the recovered summary shows.
        controller.begin(target: nil)
        await controller.settled()
        #expect(controller.engine == nil)

        controller.save()
        await controller.settled()
        #expect(!controller.recovered)
        #expect(try await stored().map(\.status) == [.saved])
        // Only once per launch.
        controller.recoverOnLaunch()
        await controller.settled()
        #expect(controller.summary == nil)
    }

    // MARK: - Helpers

    private func stored() async throws -> [Workout] {
        await controller.storeIdle()
        return try ModelContext(await store.container()).fetch(FetchDescriptor<Workout>())
    }

    private func advance(to seconds: Int) async throws {
        clock.now = .seconds(seconds)
        controller.update()
        await controller.storeIdle()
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

    private func startRunning() async throws {
        try await connectDemo()
        controller.begin(target: nil)
        controller.start()
        await controller.settled()
        #expect(controller.engine?.phase == .running)
    }

    private func stop() {
        controller.cancel()
        deviceManager.scenePhaseChanged(.background)
    }
}
