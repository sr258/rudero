import Foundation
import Testing
import RowerKit
@testable import Rower

/// Storage, effective source, selection rule, start rule and the source at the Health/export call
/// sites (S09b T4a; UC-31 AC2, AC4, AC6).
@MainActor
struct CalorieSettingsTests {
    let year = 2026
    let suite = "CalorieSettingsTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private func fillProfile() {
        defaults.set(1980, forKey: ProfileKeys.birthYear)
        defaults.set(80.0, forKey: ProfileKeys.weightKg)
        defaults.set(Sex.male.rawValue, forKey: ProfileKeys.sex)
    }

    @Test func defaultsToEstimateWhenAbsent() {
        #expect(CalorieSettings.preferred(defaults: defaults) == .estimate)
        defaults.set("garbage", forKey: CalorieSettings.sourceKey)
        #expect(CalorieSettings.preferred(defaults: defaults) == .estimate)
    }

    @Test func effectiveIsConsoleWhileTheProfileIsIncomplete() {
        #expect(CalorieSettings.effectiveSource(defaults: defaults, year: year) == .console)
        defaults.set(1980, forKey: ProfileKeys.birthYear)
        defaults.set(80.0, forKey: ProfileKeys.weightKg)
        #expect(CalorieSettings.effectiveSource(defaults: defaults, year: year) == .console)
        fillProfile()
        #expect(CalorieSettings.effectiveSource(defaults: defaults, year: year) == .estimate)
        CalorieSettings.select(.console, defaults: defaults, year: year)
        #expect(CalorieSettings.effectiveSource(defaults: defaults, year: year) == .console)
    }

    @Test func canSelectEstimateOnlyWithACompleteProfile() {
        let empty = Profile()
        let full = Profile(birthYear: 1980, weightKg: 80, sex: .female)
        #expect(CalorieSettingRules.canSelect(.console, profile: empty, year: year))
        #expect(!CalorieSettingRules.canSelect(.estimate, profile: empty, year: year))
        #expect(CalorieSettingRules.canSelect(.estimate, profile: full, year: year))
    }

    @Test func selectIgnoresAnUnusableChoice() {
        #expect(!CalorieSettings.select(.estimate, defaults: defaults, year: year))
        #expect(defaults.object(forKey: CalorieSettings.sourceKey) == nil)
        #expect(CalorieSettings.select(.console, defaults: defaults, year: year))
        #expect(defaults.string(forKey: CalorieSettings.sourceKey) == "console")
    }

    @Test func sexIsStoredAndRead() {
        #expect(Profile.stored(in: defaults).sex == .notSpecified)
        defaults.set(Sex.female.rawValue, forKey: ProfileKeys.sex)
        #expect(Profile.stored(in: defaults).sex == .female)
        defaults.set("unknown", forKey: ProfileKeys.sex)
        #expect(Profile.stored(in: defaults).sex == .notSpecified)
    }

    @Test func startPassesTheProfileEvenWithSourceConsole() {
        fillProfile()
        CalorieSettings.select(.console, defaults: defaults, year: year)
        let start = CalorieSettings.sessionStart(defaults: defaults, year: year)
        #expect(start.source == .console)
        #expect(start.profile == CalorieProfile(weightKg: 80, age: 46, sex: .male))
        #expect(CalorieSettings.sessionStart(defaults: UserDefaults(suiteName: suite + "x")!, year: year).profile == nil)
    }

    @Test func runnerStartsTheEngineWithTheEffectiveSource() async {
        fillProfile()
        let manager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor(), bluetoothAllowed: true)
        let controller = SessionController(deviceManager: manager, defaultsSuite: suite)
        // The runner uses the current year; birth year 1980 is complete in any year.
        CalorieSettings.select(.console, defaults: defaults, year: CurrentYear.value)
        controller.begin(target: nil)
        await controller.settled()
        #expect(controller.engine?.calorieSource == .console)
        #expect(controller.snapshot?.estimatedCalories != nil)
        controller.cancel()
        await controller.settled()

        CalorieSettings.select(.estimate, defaults: defaults, year: CurrentYear.value)
        controller.begin(target: nil)
        await controller.settled()
        #expect(controller.engine?.calorieSource == .estimate)
        controller.cancel()
        await controller.settled()
    }

    @Test func deleteAllDataResetsBothKeys() async throws {
        fillProfile()
        CalorieSettings.select(.console, defaults: defaults, year: year)
        let manager = DeviceManager(ble: BLERower(defaultsSuite: suite), strap: FakeHeartRateSensor(), bluetoothAllowed: true)
        try await SettingsView.deleteAllData(store: WorkoutStore(inMemory: true), deviceManager: manager,
                                             defaults: defaults, domain: suite)
        #expect(defaults.object(forKey: CalorieSettings.sourceKey) == nil)
        #expect(defaults.object(forKey: ProfileKeys.sex) == nil)
        #expect(CalorieSettings.preferred(defaults: defaults) == .estimate)
        #expect(Profile.stored(in: defaults).sex == .notSpecified)
    }

    private func estimateWorkout() -> (summary: WorkoutSummary, samples: [WorkoutSample]) {
        var summary = makeSummary(start: Date(timeIntervalSince1970: 1_700_000_000), elapsed: 3)
        summary.calories = 2
        summary.estimatedCalories = 9
        summary.calorieSource = .estimate
        let samples = [
            WorkoutSample(t: 1, distance: 5, strokes: 1, calories: 0, spm: 20, hr: 120, caloriesEstimate: 3),
            WorkoutSample(t: 2, distance: 10, strokes: 2, calories: 1, spm: 22, hr: 125, caloriesEstimate: 6),
            WorkoutSample(t: 3, distance: 15, strokes: 3, calories: 2, spm: 22, hr: 125, caloriesEstimate: 9)]
        return (summary, samples)
    }

    @Test func exportWritesTheGivenSource() throws {
        let w = estimateWorkout()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CalExport-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try WorkoutExport.write(summary: w.summary, samples: w.samples, source: .estimate,
                                          format: .tcx, directory: directory)
        let written = try Data(contentsOf: url)
        #expect(written == ExportFormat.tcx.data(summary: w.summary, samples: w.samples, source: .estimate))
        #expect(written != ExportFormat.tcx.data(summary: w.summary, samples: w.samples, source: .console))
    }

    @Test func healthWritesTheEffectiveSource() async throws {
        fillProfile()
        let store = WorkoutStore(inMemory: true)
        let w = estimateWorkout()
        defaults.set(true, forKey: HealthSync.enabledKey)
        let writer = FakeHealthWriter(status: .authorized)
        let sync = HealthSync(writer: writer, defaults: defaults)
        sync.store = store
        store.health = sync
        await sync.start()
        await store.checkpoint(summary: w.summary, samplesData: try WorkoutSampleCodec.encode(w.samples), status: .ended)
        await store.save(id: w.summary.id)
        await sync.idle()
        let estimate = HealthWorkoutData.make(summary: w.summary, samples: w.samples, source: .estimate)
        #expect(writer.writes.first?.data == estimate)
        #expect(estimate.energyKcal == 9)
    }
}
