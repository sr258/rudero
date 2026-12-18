import Foundation
import Testing
import RowerKit
@testable import Rower

/// `HealthSync` and the store hooks with `FakeHealthWriter` and an in-memory store (S06c
/// Decisions 8, 9, 11; UC-16 AC4, UC-17 AC3, UC-22 AC4–AC7, UC-24 AC2). Every test uses its own
/// defaults suite.
@MainActor
struct HealthSyncTests {
    let suite = "HealthSyncTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let store = WorkoutStore(inMemory: true)

    init() {
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    /// A sync wired to the store like in `RowerApp` and started like in `RootView`; `enabled`
    /// writes the key first.
    private func makeSync(_ writer: FakeHealthWriter, enabled: Bool) async -> HealthSync {
        defaults.set(enabled, forKey: HealthSync.enabledKey)
        let sync = HealthSync(writer: writer, defaults: defaults)
        sync.store = store
        store.health = sync
        await sync.start()
        return sync
    }

    /// Inserts an unsaved workout (as a checkpoint does) and returns its summary.
    @discardableResult
    private func record(samples: [WorkoutSample]? = nil, start: Date = Date(timeIntervalSince1970: 1_700_000_000)) async -> WorkoutSummary {
        let summary = makeSummary(start: start, elapsed: 600)
        await store.checkpoint(summary: summary, samplesData: samples.map { try! WorkoutSampleCodec.encode($0) },
                         status: .ended)
        return summary
    }

    private func samples() -> [WorkoutSample] {
        [WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, spm: 20, hr: 120),
         WorkoutSample(t: 2, distance: 10, strokes: 1, calories: 0, spm: 22),
         WorkoutSample(t: 3, distance: 15, strokes: 2, calories: 1, spm: 22, hr: 125)]
    }

    // MARK: - Save

    @Test func saveWritesTheCooldownToo() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let samples = samples()
        let cooldownSamples = [WorkoutSample(t: 1, distance: 3, strokes: 1, calories: 0, spm: 16, hr: 110),
                               WorkoutSample(t: 2, distance: 6, strokes: 2, calories: 1, spm: 16, hr: 105)]
        var summary = makeSummary(start: Date(timeIntervalSince1970: 1_700_000_000), elapsed: 600)
        summary.cooldown = CooldownSummary(elapsed: .seconds(2), distanceMeters: 6, strokes: 2, calories: 1)
        await store.checkpoint(summary: summary, samplesData: try! WorkoutSampleCodec.encode(samples),
                               cooldownSamplesData: try! WorkoutSampleCodec.encode(cooldownSamples), status: .ended)

        await store.save(id: summary.id)
        await sync.idle()

        let expected = HealthWorkoutData.make(summary: summary, samples: samples, cooldownSamples: cooldownSamples)
        #expect(writer.writes.first?.data == expected)
        #expect(expected.end == summary.startDate.addingTimeInterval(602))
        #expect(expected.heartRates.count == 4)
    }

    @Test func backfillWritesTheCooldownOfSavedWorkouts() async {
        let examples = DemoWorkoutGenerator.examples(now: Date()).filter { $0.summary.cooldown != nil }
        let example = try! #require(examples.first)
        await store.insert(bulk: [example])
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)

        sync.backfill(store: store)
        await sync.idle()

        #expect(writer.writes.first?.data == HealthWorkoutData.make(
            summary: example.summary, samples: example.samples, cooldownSamples: example.cooldownSamples))
    }

    @Test func saveWritesOnceWithMappedData() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let samples = samples()
        let summary = await record(samples: samples)

        await store.save(id: summary.id)
        await sync.idle()

        #expect(writer.writes.count == 1)
        #expect(writer.writes.first?.id == summary.id)
        #expect(writer.writes.first?.data == HealthWorkoutData.make(summary: summary, samples: samples))
        #expect(writer.writes.first?.data.heartRates.count == 2)
    }

    @Test func saveWithoutSamplesWritesWithoutHeartRate() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let summary = await record(samples: nil)

        await store.save(id: summary.id)
        await sync.idle()

        #expect(writer.writes.map(\.id) == [summary.id])
        #expect(writer.writes.first?.data.heartRates == [])
        #expect(writer.writes.first?.data.energyKcal == summary.calories)
    }

    @Test(arguments: [
        (true, HealthAuthorization.authorized, false),   // off
        (true, HealthAuthorization.denied, true),        // denied
        (false, HealthAuthorization.authorized, true),   // unavailable
    ])
    func saveIsSkippedUnlessOnAndAuthorized(available: Bool, status: HealthAuthorization, enabled: Bool) async {
        let writer = FakeHealthWriter(isAvailable: available, status: status)
        let sync = await makeSync(writer, enabled: enabled)
        let summary = await record(samples: samples())

        await store.save(id: summary.id)
        await sync.idle()

        #expect(writer.writes.isEmpty)
    }

    @Test func discardTouchesNoHealth() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let summary = await record(samples: samples())

        await store.discard(id: summary.id)
        await sync.idle()

        #expect(await store.samplesData(id: summary.id) == nil)
        #expect(writer.writes.isEmpty)
        #expect(writer.deletes.isEmpty)
    }

    @Test func writerErrorDoesNotStopLaterOperations() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        writer.error = FakeHealthWriter.FakeError()
        let first = await record()
        await store.save(id: first.id)
        await sync.idle()
        #expect(writer.writes.isEmpty)
        #expect(await store.savedSummaries(filter: .all).map(\.id) == [first.id])

        writer.error = nil
        let second = await record(start: Date(timeIntervalSince1970: 1_700_100_000))
        await store.save(id: second.id)
        await sync.idle()
        #expect(writer.writes.map(\.id) == [second.id])
    }

    // MARK: - Delete

    @Test(arguments: [
        (HealthAuthorization.authorized, true, true),
        (HealthAuthorization.notDetermined, true, true),
        (HealthAuthorization.authorized, false, false),
        (HealthAuthorization.denied, true, false),
    ])
    func deleteRemovesFromHealthOnlyWhileOn(status: HealthAuthorization, enabled: Bool, deletes: Bool) async {
        let writer = FakeHealthWriter(status: status)
        let sync = await makeSync(writer, enabled: enabled)
        let summary = await record()
        await store.save(id: summary.id)
        #expect(sync.deletesFromHealth == deletes)

        await store.delete(id: summary.id)
        await sync.idle()

        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(writer.deletes == (deletes ? [summary.id] : []))
    }

    @Test func deleteOfUnknownWorkoutTouchesNoHealth() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        await store.delete(id: UUID())
        await sync.idle()
        #expect(writer.deletes.isEmpty)
    }

    @Test func deleteUnavailableTouchesNoHealth() async {
        let writer = FakeHealthWriter(isAvailable: false, status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let summary = await record()
        await store.save(id: summary.id)
        await store.delete(id: summary.id)
        await sync.idle()
        #expect(!sync.deletesFromHealth)
        #expect(writer.deletes.isEmpty)
    }

    /// A slow write (large samples to decode) still finishes before the following delete.
    @Test func saveThenDeleteKeepsOrder() async {
        let writer = OrderRecordingWriter()
        defaults.set(true, forKey: HealthSync.enabledKey)
        let sync = HealthSync(writer: writer, defaults: defaults)
        store.health = sync
        await sync.start()
        let many = (1...20_000).map { WorkoutSample(t: $0, distance: $0 * 4, strokes: $0 / 3, calories: $0 / 10, spm: 24, hr: 130) }
        let summary = await record(samples: many)

        await store.save(id: summary.id)
        await store.delete(id: summary.id)
        await sync.idle()

        #expect(writer.log == ["write \(summary.id)", "delete \(summary.id)"])
    }

    @Test func deleteAllTouchesNoHealth() async throws {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let summary = await record()
        await store.save(id: summary.id)
        await sync.idle()
        #expect(writer.writes.count == 1)

        try await store.deleteAll()
        await sync.idle()

        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(writer.deletes.isEmpty)
        #expect(writer.writes.count == 1)
    }

    // MARK: - Setting

    /// NFR-24, S09c Decision 13: creating the sync (in `RowerApp.init`) reads nothing from
    /// HealthKit; `start()` (after the first frame) does.
    @Test func initDoesNotQueryHealthUntilStart() async {
        let writer = FakeHealthWriter(status: .authorized)
        defaults.set(true, forKey: HealthSync.enabledKey)
        let sync = HealthSync(writer: writer, defaults: defaults)
        #expect(writer.authorizationReads == 0)
        #expect(writer.authorizationRequests == 0)
        #expect(sync.isEnabled)
        #expect(sync.authorization == .notDetermined)

        await sync.start()
        #expect(writer.authorizationReads == 1)
        #expect(writer.authorizationRequests == 0)
        #expect(sync.state == .on)
    }

    /// The initial scene phase does not refresh (the first read is `start()`); later changes to
    /// active do (S09c Decision 13).
    @Test func scenePhaseRefreshesOnlyOnLaterActivation() {
        #expect(!RowerApp.refreshesHealth(from: .active, to: .active))
        #expect(!RowerApp.refreshesHealth(from: .inactive, to: .inactive))
        #expect(RowerApp.refreshesHealth(from: .inactive, to: .active))
        #expect(RowerApp.refreshesHealth(from: .background, to: .active))
        #expect(!RowerApp.refreshesHealth(from: .active, to: .inactive))
    }

    @Test func offByDefault() {
        let writer = FakeHealthWriter()
        let sync = HealthSync(writer: writer, defaults: defaults)
        #expect(!sync.isEnabled)
        #expect(sync.state == .off)
        #expect(sync.needsExplanation)
        #expect(!sync.deletesFromHealth)
    }

    @Test func states() async {
        #expect(await makeSync(FakeHealthWriter(isAvailable: false, status: .authorized), enabled: true).state == .unavailable)
        #expect(await makeSync(FakeHealthWriter(status: .authorized), enabled: false).state == .off)
        #expect(await makeSync(FakeHealthWriter(status: .authorized), enabled: true).state == .on)
        #expect(await makeSync(FakeHealthWriter(status: .notDetermined), enabled: true).state == .on)
        #expect(await makeSync(FakeHealthWriter(status: .denied), enabled: true).state == .denied)
        #expect(await makeSync(FakeHealthWriter(status: .denied), enabled: false).state == .off)
        #expect(!(await makeSync(FakeHealthWriter(status: .authorized), enabled: false)).needsExplanation)
        #expect(await makeSync(FakeHealthWriter(status: .denied), enabled: false).needsExplanation)
    }

    @Test func enableRequestsAuthorizationOnlyWhenNotAuthorized() async {
        let fresh = FakeHealthWriter(status: .notDetermined)
        let sync = await makeSync(fresh, enabled: false)
        await sync.enable()
        await sync.idle()
        #expect(fresh.authorizationRequests == 1)
        #expect(sync.isEnabled)
        #expect(defaults.bool(forKey: HealthSync.enabledKey))
        #expect(sync.state == .on)
        #expect(!sync.needsExplanation)

        let granted = FakeHealthWriter(status: .authorized)
        let other = await makeSync(granted, enabled: false)
        await other.enable()
        await other.idle()
        #expect(granted.authorizationRequests == 0)
        #expect(other.state == .on)
    }

    @Test func enableDeniedShowsDenied() async {
        let writer = FakeHealthWriter(status: .notDetermined, authorizationResult: .denied)
        let sync = await makeSync(writer, enabled: false)
        await sync.enable()
        await sync.idle()
        #expect(sync.state == .denied)
        #expect(!sync.deletesFromHealth)
    }

    @Test func enableFailureLeavesSettingOff() async {
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        let throwing = FakeHealthWriter(status: .notDetermined)
        throwing.error = FakeHealthWriter.FakeError()
        let noDialog = FakeHealthWriter(status: .notDetermined, authorizationResult: .notDetermined)
        for writer in [throwing, noDialog] {
            let sync = await makeSync(writer, enabled: false)
            await sync.enable()
            await sync.idle()
            #expect(writer.authorizationRequests == 1)
            #expect(!sync.isEnabled)
            #expect(!defaults.bool(forKey: HealthSync.enabledKey))
            #expect(sync.state == .off)
            #expect(sync.enableFailed)
            #expect(sync.pendingBackfillCount == nil)
            #expect(!defaults.bool(forKey: HealthSync.backfillOfferedKey))
            let summary = await record()
            await store.save(id: summary.id)
            await sync.idle()
            #expect(writer.writes.isEmpty)

            sync.dismissEnableFailure()
            #expect(!sync.enableFailed)
        }
    }

    @Test func enableRetryClearsFailureAndSucceeds() async {
        let writer = FakeHealthWriter(status: .notDetermined)
        writer.error = FakeHealthWriter.FakeError()
        let sync = await makeSync(writer, enabled: false)
        await sync.enable()
        await sync.idle()
        #expect(sync.enableFailed)

        writer.error = nil
        await sync.enable()
        await sync.idle()
        #expect(!sync.enableFailed)
        #expect(sync.state == .on)
    }

    @Test func disableIsImmediateAndStopsWrites() async {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        sync.disable()
        #expect(!sync.isEnabled)
        #expect(!defaults.bool(forKey: HealthSync.enabledKey))
        #expect(sync.state == .off)

        let summary = await record()
        await store.save(id: summary.id)
        await sync.idle()
        #expect(writer.writes.isEmpty)
    }

    // MARK: - Earlier workouts

    @Test func backfillIsOfferedOnceAndNeverAgain() async {
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 3, now: Date()))
        let writer = FakeHealthWriter(status: .notDetermined)
        let sync = await makeSync(writer, enabled: false)

        await sync.enable()
        await sync.idle()
        #expect(sync.pendingBackfillCount == 3)
        #expect(defaults.bool(forKey: HealthSync.backfillOfferedKey))

        sync.pendingBackfillCount = nil   // "Not Now"
        sync.disable()
        await sync.enable()
        await sync.idle()
        #expect(sync.pendingBackfillCount == nil)
        await sync.refresh()
        await sync.idle()
        #expect(sync.pendingBackfillCount == nil)
        #expect(writer.writes.isEmpty)
    }

    @Test func backfillIsNotOfferedWithoutWorkoutsOrPermission() async {
        let empty = await makeSync(FakeHealthWriter(status: .notDetermined), enabled: false)
        await empty.enable()
        await empty.idle()
        #expect(empty.pendingBackfillCount == nil)
        #expect(!defaults.bool(forKey: HealthSync.backfillOfferedKey))

        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        let denied = await makeSync(FakeHealthWriter(status: .notDetermined, authorizationResult: .denied), enabled: false)
        await denied.enable()
        await denied.idle()
        #expect(denied.pendingBackfillCount == nil)
        #expect(!defaults.bool(forKey: HealthSync.backfillOfferedKey))
    }

    @Test func backfillWritesAllSavedWorkoutsOldestFirst() async {
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 4, now: Date()))
        let unsaved = await record(start: Date())   // not saved: never written
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        let saved = await store.savedSummaries(filter: .all)
        sync.pendingBackfillCount = saved.count

        sync.backfill(store: store)
        #expect(sync.pendingBackfillCount == nil)
        await sync.idle()

        #expect(writer.writes.map(\.id) == saved.reversed().map(\.id))
        #expect(!writer.writes.map(\.id).contains(unsaved.id))
        for (write, summary) in zip(writer.writes, saved.reversed()) {
            let samples = await store.samplesData(id: summary.id).map { try! WorkoutSampleCodec.decode($0) } ?? []
            let cooldownSamples = await store.cooldownSamplesData(id: summary.id).map { try! WorkoutSampleCodec.decode($0) } ?? []
            #expect(write.data == HealthWorkoutData.make(summary: summary, samples: samples, cooldownSamples: cooldownSamples))
        }
    }

    @Test func permissionGrantedLaterOffersOnce() async {
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        let writer = FakeHealthWriter(status: .notDetermined, authorizationResult: .denied)
        let sync = await makeSync(writer, enabled: false)
        await sync.enable()
        await sync.idle()
        #expect(sync.state == .denied)
        #expect(sync.pendingBackfillCount == nil)

        writer.status = .authorized   // changed in the Health app
        await sync.refresh()
        await sync.idle()
        #expect(sync.state == .on)
        #expect(sync.pendingBackfillCount == 2)

        sync.pendingBackfillCount = nil
        writer.status = .denied
        await sync.refresh()
        await sync.idle()
        writer.status = .authorized
        await sync.refresh()
        await sync.idle()
        #expect(sync.pendingBackfillCount == nil)
    }

    /// The first read after launch (`start()`) is not a permission change: workouts saved while
    /// on were already written, so no earlier-workouts offer appears (S09c Decision 13).
    @Test func startWithPermissionOffersNoBackfill() async {
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        await sync.refresh()
        await sync.idle()
        #expect(sync.state == .on)
        #expect(sync.pendingBackfillCount == nil)
        #expect(!defaults.bool(forKey: HealthSync.backfillOfferedKey))
    }

    // MARK: - `-health` launch argument (UI-test state)

    /// A run that stopped after the earlier-workouts offer must not hide the offer from the next
    /// run on the same simulator: `off` and `fail` start from a fresh setting.
    @Test(arguments: ["off", "fail"])
    func healthLaunchArgumentStartsFresh(_ value: String) {
        defaults.set(true, forKey: HealthSync.enabledKey)
        defaults.set(true, forKey: HealthSync.backfillOfferedKey)

        #expect(LaunchOptions.healthWriter(value, defaults: defaults) != nil)

        #expect(!defaults.bool(forKey: HealthSync.enabledKey))
        #expect(defaults.object(forKey: HealthSync.backfillOfferedKey) == nil)
    }

    @Test func noHealthLaunchArgumentUsesTheRealWriter() {
        defaults.set(true, forKey: HealthSync.backfillOfferedKey)
        #expect(LaunchOptions.healthWriter(nil, defaults: defaults) == nil)
        #expect(defaults.bool(forKey: HealthSync.backfillOfferedKey))
    }

    // MARK: - Delete all data (UC-24 AC2)

    @Test func deleteAllDataResetsTheSetting() async throws {
        let writer = FakeHealthWriter(status: .authorized)
        let sync = await makeSync(writer, enabled: true)
        defaults.set(true, forKey: HealthSync.backfillOfferedKey)
        sync.pendingBackfillCount = 5
        let manager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor(),
                                    bluetoothAllowed: true)

        try await SettingsView.deleteAllData(store: store, deviceManager: manager, defaults: defaults,
                                             domain: suite, health: sync)

        #expect(defaults.object(forKey: HealthSync.enabledKey) == nil)
        #expect(defaults.object(forKey: HealthSync.backfillOfferedKey) == nil)
        #expect(!sync.isEnabled)
        #expect(sync.state == .off)
        #expect(!defaults.bool(forKey: ProfileKeys.onboardingCompleted))
        #expect(sync.pendingBackfillCount == nil)
        let summary = await record()
        await store.save(id: summary.id)
        await sync.idle()
        #expect(writer.writes.isEmpty)

        // The offer can appear again.
        await sync.enable()
        await sync.idle()
        #expect(sync.pendingBackfillCount == 1)
    }
}

/// Records the order of writes and deletes; the write yields a few times first.
@MainActor private final class OrderRecordingWriter: HealthWriter {
    var log: [String] = []
    var isAvailable: Bool { true }
    func authorization() async -> HealthAuthorization { .authorized }
    func requestAuthorization() async throws -> HealthAuthorization { .authorized }
    func write(id: UUID, data: HealthWorkoutData) async throws {
        for _ in 0..<5 { await Task.yield() }
        log.append("write \(id)")
    }
    func delete(id: UUID) async throws { log.append("delete \(id)") }
}
