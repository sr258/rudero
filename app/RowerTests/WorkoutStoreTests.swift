import Foundation
import SwiftData
import Testing
import RowerKit
@testable import Rower

/// `WorkoutStore` and the schema (S04 Decisions 9–11, 14; S06 Decisions 13–15, 29; UC-16 AC3,
/// UC-10 AC2, UC-24 AC1, NFR-18).
@MainActor
struct WorkoutStoreTests {
    let store = WorkoutStore(inMemory: true)

    @Test func defaultStoreURLRule() {
        let support = URL(fileURLWithPath: "/tmp/Support", isDirectory: true)
        let mac = WorkoutStore.defaultStoreURL(platformIsMac: true, applicationSupport: support,
                                               bundleID: "de.example.app")
        #expect(mac?.path == "/tmp/Support/de.example.app/Rower.store")
        let fallback = WorkoutStore.defaultStoreURL(platformIsMac: true, applicationSupport: support,
                                                    bundleID: nil)
        #expect(fallback?.path == "/tmp/Support/de.rettig.rower/Rower.store")
        #expect(WorkoutStore.defaultStoreURL(platformIsMac: false, applicationSupport: support,
                                             bundleID: "x") == nil)
    }

    @Test func schemaIsVersionFour() async {
        #expect(RowerSchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
        #expect(RowerSchemaV2.versionIdentifier == Schema.Version(2, 0, 0))
        #expect(RowerSchemaV3.versionIdentifier == Schema.Version(3, 0, 0))
        #expect(RowerSchemaV4.versionIdentifier == Schema.Version(4, 0, 0))
        #expect(RowerMigrationPlan.schemas.count == 4)
        #expect(RowerMigrationPlan.stages.count == 3)
        #expect(RowerSchemaV4.models.count == 2)
        let attributes = Schema(versionedSchema: RowerSchemaV4.self).entities
            .first { $0.name == "Workout" }?.attributes.map(\.name) ?? []
        for name in ["cooldownSeconds", "cooldownDistanceMeters", "cooldownStrokes", "cooldownCalories",
                     "cooldownSamplesData", "samplesData", "estimatedCalories",
                     "cooldownEstimatedCalories", "calorieSourceRaw"] {
            #expect(attributes.contains(name))
        }
        await store.opened()
        #expect(!store.isTemporary)
    }

    /// NFR-18: a store written with schema V1 opens through `WorkoutStore` (V3 + migration plan),
    /// keeps its workout and accepts saved plans.
    @Test func migratesVersionOneStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreMigration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        let summary = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        do {
            let schema = Schema(versionedSchema: RowerSchemaV1.self)
            let container = try ModelContainer(for: schema,
                                               configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            let workout = RowerSchemaV1.Workout()
            context.insert(workout)
            fill(workout, from: summary, samples: nil)
            try context.save()
        }
        let store = WorkoutStore(url: url)
        await store.opened()
        #expect(!store.isTemporary)
        #expect(await store.savedSummaries(filter: .all) == [summary])
        #expect(await store.savedSummaries(filter: .all).first?.cooldown == nil)
        let plan = IntervalWorkout(name: "Test", repetitions: 3,
                                   work: IntervalPhase(length: .time(seconds: 60), level: 14),
                                   rest: IntervalPhase(length: .time(seconds: 30), level: 4))
        await store.saveInterval(plan)
        #expect(await store.savedIntervals() == [plan])
        #expect(await WorkoutStore(url: url).savedIntervals() == [plan])
    }

    /// NFR-18, ADR 0007: a store written with schema V2 (workouts with samples and a saved plan)
    /// opens through `WorkoutStore` with everything intact and no cooldown.
    @Test func migratesVersionTwoStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreMigrationV2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        let reached = makeSummary(start: Date(timeIntervalSince1970: 2_000), target: .distance(meters: 2_000),
                                  elapsed: 480, targetReached: true)
        let justRow = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 600, distance: 1_500)
        let unsaved = makeSummary(start: Date(timeIntervalSince1970: 3_000), target: .time(seconds: 600),
                                  elapsed: 300)
        let sampleData = samples(levels: [8, 9, 10])
        let plan = IntervalWorkout(name: "Kept", repetitions: 4,
                                   work: IntervalPhase(length: .time(seconds: 60), level: 12),
                                   rest: IntervalPhase(length: .time(seconds: 30), level: 3))
        do {
            let schema = Schema(versionedSchema: RowerSchemaV2.self)
            let container = try ModelContainer(for: schema,
                                               configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            for (summary, status) in [(reached, WorkoutStatus.saved), (justRow, .saved), (unsaved, .ended)] {
                let workout = RowerSchemaV1.Workout()
                context.insert(workout)
                fill(workout, from: summary, samples: sampleData)
                workout.statusRaw = status.rawValue
            }
            let stored = RowerSchemaV2.SavedPlan()
            context.insert(stored)
            stored.id = plan.id
            stored.name = plan.name
            stored.planData = try JSONEncoder().encode(plan)
            try context.save()
        }
        let store = WorkoutStore(url: url)
        await store.opened()
        #expect(!store.isTemporary)
        let saved = await store.savedSummaries(filter: .all)
        #expect(saved == [reached, justRow])
        #expect(saved.allSatisfy { $0.cooldown == nil })
        #expect(await store.samplesData(id: reached.id) == sampleData)
        #expect(await store.cooldownSamplesData(id: reached.id) == nil)
        #expect(await store.savedIntervals() == [plan])
        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == unsaved)
        #expect(recovered.0.cooldown == nil)
        #expect(recovered.1 == sampleData)
    }

    /// NFR-18, ADR 0008: a store written with schema V3 (workouts, one with a cooldown, an unsaved
    /// one) opens through `WorkoutStore` with everything intact and no estimates.
    @Test func migratesVersionThreeStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreMigrationV3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        var withCooldown = makeSummary(start: Date(timeIntervalSince1970: 2_000), target: .distance(meters: 2_000),
                                       elapsed: 480, targetReached: true)
        withCooldown.cooldown = Self.cooldown
        let plain = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 600, distance: 1_500)
        let unsaved = makeSummary(start: Date(timeIntervalSince1970: 3_000), target: .time(seconds: 600),
                                  elapsed: 300)
        let sampleData = samples(levels: [8, 9, 10])
        let cooldownData = cooldownSamples()
        do {
            let schema = Schema(versionedSchema: RowerSchemaV3.self)
            let container = try ModelContainer(for: schema,
                                               configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            for (summary, status) in [(withCooldown, WorkoutStatus.saved), (plain, .saved), (unsaved, .ended)] {
                let workout = RowerSchemaV3.Workout()
                context.insert(workout)
                workout.id = summary.id
                workout.startDate = summary.startDate
                workout.statusRaw = status.rawValue
                workout.typeRaw = WorkoutType.of(summary.target).rawValue
                workout.targetData = summary.target.flatMap { try? JSONEncoder().encode($0) }
                workout.targetReached = summary.targetReached
                workout.elapsedSeconds = Workout.seconds(summary.elapsed)
                workout.distanceMeters = summary.distanceMeters
                workout.strokes = summary.strokes
                workout.calories = summary.calories
                workout.averagePaceSeconds = summary.averagePace.map(Workout.seconds)
                workout.averageSPM = summary.averageSPM
                workout.maxSPM = summary.maxSPM
                workout.samplesData = sampleData
                if let cooldown = summary.cooldown {
                    workout.cooldownSeconds = Workout.seconds(cooldown.elapsed)
                    workout.cooldownDistanceMeters = cooldown.distanceMeters
                    workout.cooldownStrokes = cooldown.strokes
                    workout.cooldownCalories = cooldown.calories
                    workout.cooldownSamplesData = cooldownData
                }
            }
            try context.save()
        }
        let store = WorkoutStore(url: url)
        await store.opened()
        #expect(!store.isTemporary)
        let saved = await store.savedSummaries(filter: .all)
        #expect(saved == [withCooldown, plain])
        #expect(saved.allSatisfy { $0.estimatedCalories == nil && $0.calorieSource == nil })
        #expect(saved.first { $0.id == withCooldown.id }?.cooldown?.estimatedCalories == nil)
        #expect(saved.first { $0.id == withCooldown.id }?.cooldown?.calories == 31)
        #expect(await store.samplesData(id: withCooldown.id) == sampleData)
        #expect(await store.cooldownSamplesData(id: withCooldown.id) == cooldownData)
        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == unsaved)
        #expect(recovered.0.estimatedCalories == nil)
    }

    /// Fills a V1/V2 workout column by column (the V1 class has no `update(from:)`).
    private func fill(_ workout: RowerSchemaV1.Workout, from summary: WorkoutSummary, samples: Data?) {
        workout.id = summary.id
        workout.startDate = summary.startDate
        workout.statusRaw = WorkoutStatus.saved.rawValue
        workout.typeRaw = WorkoutType.of(summary.target).rawValue
        workout.targetData = summary.target.flatMap { try? JSONEncoder().encode($0) }
        workout.targetReached = summary.targetReached
        workout.elapsedSeconds = Workout.seconds(summary.elapsed)
        workout.distanceMeters = summary.distanceMeters
        workout.strokes = summary.strokes
        workout.calories = summary.calories
        workout.averagePaceSeconds = summary.averagePace.map(Workout.seconds)
        workout.averageSPM = summary.averageSPM
        workout.maxSPM = summary.maxSPM
        workout.averageHR = summary.averageHR
        workout.maxHR = summary.maxHR
        workout.samplesData = samples
    }

    // MARK: - Cooldown (ADR 0007)

    private static let cooldown = CooldownSummary(elapsed: .seconds(185), distanceMeters: 640, strokes: 58,
                                                  calories: 31)

    private func cooldownSampleList(count: Int = 3) -> [WorkoutSample] {
        (1...count).map {
            WorkoutSample(t: $0, distance: $0 * 3, strokes: $0, calories: 0, spm: 18, hr: 150 - $0, level: 5, pace: nil)
        }
    }

    private func cooldownSamples(count: Int = 3) -> Data {
        try! WorkoutSampleCodec.encode(cooldownSampleList(count: count))
    }

    /// Decoded, since `JSONEncoder` key order differs between encodings.
    private func decodedCooldown(_ store: WorkoutStore, id: UUID) async throws -> [WorkoutSample] {
        try WorkoutSampleCodec.decode(try #require(await store.cooldownSamplesData(id: id)))
    }

    @Test func workoutSummaryRoundTripWithCooldown() throws {
        var summary = makeSummary(target: .distance(meters: 2_000), elapsed: 492, targetReached: true)
        summary.cooldown = Self.cooldown
        let workout = Workout()
        workout.update(from: summary)
        #expect(workout.summary == summary)
        #expect(workout.cooldownSeconds == 185)
        #expect(workout.cooldownDistanceMeters == 640)
        #expect(workout.cooldownStrokes == 58)
        #expect(workout.cooldownCalories == 31)
        // The result columns stay the workout's own (UC-08 AC8).
        #expect(workout.elapsedSeconds == 492)
        #expect(workout.distanceMeters == 2_000)

        summary.cooldown = nil
        workout.update(from: summary)
        #expect(workout.summary == summary)
        #expect(workout.cooldownSeconds == nil && workout.cooldownDistanceMeters == nil)
        #expect(workout.cooldownStrokes == nil && workout.cooldownCalories == nil)
    }

    /// ADR 0008: the estimate columns, the source and the cooldown estimate survive the mapping,
    /// a checkpoint, a save and a relaunch (recovery).
    @Test func estimateFieldsRoundTripAndAreRecovered() async throws {
        var summary = makeSummary(target: .calories(50), elapsed: 480, targetReached: true)
        summary.estimatedCalories = 74
        summary.calorieSource = .estimate
        summary.cooldown = CooldownSummary(elapsed: .seconds(185), distanceMeters: 640, strokes: 58,
                                           calories: 31, estimatedCalories: 22)
        let workout = Workout()
        workout.update(from: summary)
        #expect(workout.summary == summary)
        #expect(workout.estimatedCalories == 74)
        #expect(workout.cooldownEstimatedCalories == 22)
        #expect(workout.calorieSourceRaw == "estimate")
        // The console value stays next to the estimate.
        #expect(workout.calories == summary.calories)

        summary.calorieSource = .console
        summary.estimatedCalories = nil
        summary.cooldown = nil
        workout.update(from: summary)
        #expect(workout.summary == summary)
        #expect(workout.calorieSourceRaw == "console")
        #expect(workout.estimatedCalories == nil && workout.cooldownEstimatedCalories == nil)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreEstimate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        var running = makeSummary(target: .calories(50), elapsed: 300)
        running.estimatedCalories = 41
        running.calorieSource = .estimate
        do {
            let first = WorkoutStore(url: url)
            await first.opened()
            await first.checkpoint(summary: running, samplesData: nil, status: .recording)
        }
        let second = WorkoutStore(url: url)
        await second.opened()
        let recovered = try #require(await second.recoverable())
        #expect(recovered.0 == running)
        #expect(recovered.0.estimatedCalories == 41)
        #expect(recovered.0.calorieSource == .estimate)
        await second.checkpoint(summary: running, samplesData: nil, status: .ended)
        await second.save(id: running.id)
        #expect(await second.savedSummaries(filter: .all) == [running])
    }

    @Test func checkpointAndSaveKeepCooldownAndItsSamples() async throws {
        var summary = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        summary.cooldown = Self.cooldown
        let workoutData = samples(levels: [10, 10])
        await store.checkpoint(summary: summary, samplesData: workoutData, cooldownSamplesData: cooldownSamples(),
                               status: .ended)
        await store.save(id: summary.id)
        #expect(await store.savedSummaries(filter: .all) == [summary])
        #expect(await store.samplesData(id: summary.id) == workoutData)
        #expect(try await decodedCooldown(store, id: summary.id) == cooldownSampleList())
    }

    /// A checkpoint without cooldown samples keeps the stored ones while the summary has a
    /// cooldown; a summary without a cooldown clears them.
    @Test func checkpointWithoutCooldownSamplesKeepsThemUntilCooldownIsGone() async throws {
        var summary = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        summary.cooldown = Self.cooldown
        await store.checkpoint(summary: summary, samplesData: nil, cooldownSamplesData: cooldownSamples(),
                               status: .ended)
        await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
        #expect(try await decodedCooldown(store, id: summary.id) == cooldownSampleList())
        summary.cooldown = nil
        await store.checkpoint(summary: summary, samplesData: nil, cooldownSamplesData: cooldownSamples(),
                               status: .ended)
        #expect(await store.cooldownSamplesData(id: summary.id) == nil)
    }

    /// UC-16 AC3 (store side): the runner checkpoints the `.ended` workout during the cooldown;
    /// after a relaunch recovery returns the result with the cooldown recorded so far.
    @Test func checkpointDuringCooldownIsRecovered() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreCooldown-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        var summary = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        let workoutData = samples(levels: [10, 10])
        do {
            let first = WorkoutStore(url: url)
            await first.opened()
            // "Target reached": checkpointed as ended without a cooldown.
            await first.checkpoint(summary: summary, samplesData: workoutData, status: .ended)
            // Two cooldown checkpoints; the second replaces the first.
            summary.cooldown = CooldownSummary(elapsed: .seconds(2), distanceMeters: 6, strokes: 2, calories: 0)
            await first.checkpoint(summary: summary, samplesData: workoutData,
                                   cooldownSamplesData: cooldownSamples(count: 2), status: .ended)
            summary.cooldown = CooldownSummary(elapsed: .seconds(3), distanceMeters: 9, strokes: 3, calories: 0)
            await first.checkpoint(summary: summary, samplesData: workoutData,
                                   cooldownSamplesData: cooldownSamples(count: 3), status: .ended)
        }
        let second = WorkoutStore(url: url)
        await second.opened()
        let recovered = try #require(await second.recoverable())
        #expect(recovered.0 == summary)
        #expect(recovered.0.cooldown?.elapsed == .seconds(3))
        #expect(recovered.1 == workoutData)
        #expect(try await decodedCooldown(second, id: summary.id) == cooldownSampleList(count: 3))
    }

    // MARK: - Saved intervals

    @Test func saveIntervalInsertsAndUpdatesById() async throws {
        var plan = IntervalWorkout.presets[0]
        plan.id = UUID()
        let revision = store.revision
        await store.saveInterval(plan)
        #expect(store.revision == revision + 1)
        #expect(await store.savedIntervals() == [plan])

        plan.name = "Renamed"
        plan.repetitions = 5
        plan.work.level = 12
        await store.saveInterval(plan)
        #expect(store.revision == revision + 2)
        #expect(await store.savedIntervals() == [plan])
        let stored = try await plans()
        #expect(stored.count == 1)
        #expect(stored.first?.id == plan.id)
        #expect(stored.first?.name == "Renamed")
        #expect(stored.first?.kindRaw == "intervals")
        let first = try #require(stored.first)
        #expect(first.createdAt <= first.updatedAt)
    }

    @Test func savedIntervalsLastChangedFirst() async {
        let a = IntervalWorkout(name: "A", repetitions: 2, work: IntervalPhase(length: .time(seconds: 60)),
                                rest: IntervalPhase(length: .time(seconds: 60)))
        var b = a
        b.id = UUID()
        b.name = "B"
        await store.saveInterval(a)
        await store.saveInterval(b)
        #expect(await store.savedIntervals().map(\.name) == ["B", "A"])
        await store.saveInterval(a)
        #expect(await store.savedIntervals().map(\.name) == ["A", "B"])
    }

    // MARK: dominant levels (S09d Decision 4)

    private func samples(levels: [Int?]) -> Data {
        let list = levels.enumerated().map { WorkoutSample(t: $0.offset, distance: $0.offset * 4, strokes: 0, calories: 0, level: $0.element) }
        return try! WorkoutSampleCodec.encode(list)
    }

    private func saveWorkout(_ summary: WorkoutSummary, levels: [Int?]) async {
        await store.checkpoint(summary: summary, samplesData: samples(levels: levels), status: .ended)
        await store.save(id: summary.id)
    }

    @Test func dominantLevelsAreComputedForCountingWorkoutsOnly() async {
        let counting = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        let notReached = makeSummary(target: .distance(meters: 2_000), elapsed: 480)
        let intervals = makeSummary(target: .intervals(IntervalWorkout.presets[0]), elapsed: 480, targetReached: true)
        let noLevel = makeSummary(target: .time(seconds: 600), elapsed: 600, targetReached: true)
        await saveWorkout(counting, levels: [10, 10, 12])
        await saveWorkout(notReached, levels: [10])
        await saveWorkout(intervals, levels: [10])
        await saveWorkout(noLevel, levels: [nil, nil])
        #expect(await store.dominantLevels() == [counting.id: 10])
        // `nil` levels are cached too: nothing is loaded again.
        #expect(store.levelCache.count == 2)
        #expect(store.levelCache[noLevel.id] == .some(nil))
    }

    @Test func dominantLevelsAreCachedAndClearedSynchronously() async throws {
        let a = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        let b = makeSummary(target: .distance(meters: 5_000), elapsed: 1_200, targetReached: true)
        await saveWorkout(a, levels: [8])
        #expect(await store.dominantLevels() == [a.id: 8])
        await saveWorkout(b, levels: [12])
        #expect(await store.dominantLevels() == [a.id: 8, b.id: 12])
        #expect(store.levelCache.count == 2)
        await store.delete(id: a.id)
        #expect(store.levelCache.isEmpty)
        #expect(await store.dominantLevels() == [b.id: 12])
        try await store.deleteAll()
        #expect(store.levelCache.isEmpty)
        #expect(await store.dominantLevels().isEmpty)
        await saveWorkout(a, levels: [8])
        _ = await store.dominantLevels()
        #if DEBUG
        store.contentsReplaced()
        #expect(store.levelCache.isEmpty)
        #endif
    }

    @Test func demoLevelsComeFromTheExamples() {
        let examples = DemoWorkoutGenerator.examples(now: Date())
        let levels = WorkoutStore.dominantLevels(of: examples)
        #expect(!levels.isEmpty)
        for example in examples {
            let expected = BestKey.counts(example.summary.target) ? WorkoutLevel.dominant(example.samples) : nil
            #expect(levels[example.summary.id] == expected)
        }
    }

    @Test func deleteIntervalRemovesOnlyThatPlan() async {
        let a = IntervalWorkout(name: "A", repetitions: 2, work: IntervalPhase(length: .time(seconds: 60)),
                                rest: IntervalPhase(length: .distance(meters: 200)))
        var b = a
        b.id = UUID()
        await store.saveInterval(a)
        await store.saveInterval(b)
        let revision = store.revision
        await store.deleteInterval(id: a.id)
        #expect(store.revision == revision + 1)
        #expect(await store.savedIntervals() == [b])
        await store.deleteInterval(id: UUID())
        #expect(store.revision == revision + 1)
    }

    @Test func savedIntervalsSkipsUndecodablePlans() async throws {
        let plan = IntervalWorkout.presets[0]
        await store.saveInterval(plan)
        let broken = SavedPlan()
        broken.planData = Data("not json".utf8)
        broken.updatedAt = Date.distantFuture
        let empty = SavedPlan()
        let context = ModelContext(await store.container())
        context.insert(broken)
        context.insert(empty)
        try context.save()
        #expect(try await plans().count == 3)
        #expect(await store.savedIntervals() == [plan])
    }

    @Test func filterIntervalsAndProgram() async {
        let intervals = makeSummary(start: Date(timeIntervalSince1970: 3_000),
                                    target: .intervals(IntervalWorkout.presets[0]), elapsed: 900)
        let program = makeSummary(start: Date(timeIntervalSince1970: 2_000),
                                  target: .program(ProgramRun(programID: 1, minutes: 15, peakLevel: 12)),
                                  elapsed: 900)
        let time = makeSummary(start: Date(timeIntervalSince1970: 1_000), target: .time(seconds: 600), elapsed: 600)
        for summary in [intervals, program, time] {
            await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
            await store.save(id: summary.id)
        }
        #expect(await store.savedSummaries(filter: .intervals) == [intervals])
        #expect(await store.savedSummaries(filter: .program) == [program])
        #expect(await store.savedSummaries(filter: .all).count == 3)
    }

    @Test func workoutSummaryRoundTrip() {
        let summary = makeSummary(target: .distance(meters: 2_000), elapsed: 492, targetReached: true)
        let workout = Workout()
        workout.update(from: summary)
        #expect(workout.summary == summary)
        #expect(workout.typeRaw == WorkoutType.distance.rawValue)

        let justRow = makeSummary(target: nil, elapsed: 600, distance: 0)
        workout.update(from: justRow)
        #expect(workout.summary == justRow)
        #expect(workout.targetData == nil)
        #expect(workout.typeRaw == WorkoutType.justRow.rawValue)
    }

    @Test func checkpointInsertsThenUpdates() async throws {
        var summary = makeSummary(elapsed: 10)
        await store.checkpoint(summary: summary, samplesData: Data([1]), status: .recording)
        summary.elapsed = .seconds(20)
        summary.distanceMeters = 80
        await store.checkpoint(summary: summary, samplesData: Data([1, 2]), status: .recording)
        let all = try await workouts()
        #expect(all.count == 1)
        #expect(all.first?.summary == summary)
        #expect(await store.samplesData(id: summary.id) == Data([1, 2]))
    }

    @Test func statusTransitionsAndSavedSummaries() async throws {
        let summary = makeSummary(target: .time(seconds: 600), elapsed: 600)
        await store.checkpoint(summary: summary, samplesData: nil, status: .recording)
        #expect(await store.savedSummaries(filter: .all).isEmpty)
        await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
        #expect(try await workouts().first?.status == .ended)
        #expect(await store.savedSummaries(filter: .all).isEmpty)
        let revision = store.revision
        await store.save(id: summary.id)
        #expect(store.revision == revision + 1)
        #expect(try await workouts().first?.status == .saved)
        #expect(await store.savedSummaries(filter: .all) == [summary])
        #expect(await store.savedSummaries(filter: .time) == [summary])
        #expect(await store.savedSummaries(filter: .distance).isEmpty)
    }

    @Test func savedSummariesNewestFirst() async {
        let older = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 60)
        let newer = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 60)
        for summary in [older, newer] {
            await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
            await store.save(id: summary.id)
        }
        #expect(await store.savedSummaries(filter: .all).map(\.id) == [newer.id, older.id])
    }

    @Test func discardAndDeleteRemove() async throws {
        let a = makeSummary(elapsed: 60)
        let b = makeSummary(elapsed: 60)
        await store.checkpoint(summary: a, samplesData: nil, status: .ended)
        await store.checkpoint(summary: b, samplesData: nil, status: .ended)
        await store.save(id: b.id)
        await store.discard(id: a.id)
        let revision = store.revision
        await store.delete(id: b.id)
        #expect(store.revision == revision + 1)
        #expect(try await workouts().isEmpty)
    }

    @Test func deleteAllRemovesEveryStatus() async throws {
        let saved = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 60)
        await store.checkpoint(summary: saved, samplesData: nil, status: .ended)
        await store.save(id: saved.id)
        await store.checkpoint(summary: makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 60),
                         samplesData: nil, status: .ended)
        await store.checkpoint(summary: makeSummary(start: Date(timeIntervalSince1970: 3_000), elapsed: 60),
                         samplesData: nil, status: .recording)
        await store.saveInterval(IntervalWorkout.presets[1])
        #expect(try await workouts().count == 3)
        #expect(try await plans().count == 1)
        let revision = store.revision
        try await store.deleteAll()
        #expect(try await workouts().isEmpty)
        #expect(try await plans().isEmpty)
        #expect(await store.savedIntervals().isEmpty)
        #expect(store.revision == revision + 1)
    }

    @Test func recoverableReturnsNewestUnsavedAndDeletesOlder() async throws {
        let saved = makeSummary(start: Date(timeIntervalSince1970: 3_000), elapsed: 60)
        await store.checkpoint(summary: saved, samplesData: nil, status: .ended)
        await store.save(id: saved.id)
        let old = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 30)
        let newest = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 40)
        await store.checkpoint(summary: old, samplesData: nil, status: .ended)
        await store.checkpoint(summary: newest, samplesData: Data([7]), status: .recording)

        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == newest)
        #expect(recovered.1 == Data([7]))
        #expect(Set(try await workouts().map(\.id)) == [saved.id, newest.id])
    }

    @Test func recoverableDeletesShortWorkouts() async throws {
        let old = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 30)
        let short = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 9)
        await store.checkpoint(summary: old, samplesData: nil, status: .recording)
        await store.checkpoint(summary: short, samplesData: nil, status: .recording)
        #expect(await store.recoverable() == nil)
        #expect(try await workouts().isEmpty)
        #expect(await store.recoverable() == nil)
    }

    /// Crash simulation: a second store on the same file (as after a relaunch) sees the
    /// checkpointed workout (UC-16 AC3, NFR-18).
    @Test func checkpointSurvivesReopen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        let summary = makeSummary(target: .calories(100), elapsed: 75)
        let samples = [WorkoutSample(t: 1, distance: 4, strokes: 0, calories: 0, spm: 22, hr: nil, level: 9, pace: nil)]
        do {
            let first = WorkoutStore(url: url)
            await first.opened()
            #expect(!first.isTemporary)
            await first.checkpoint(summary: summary, samplesData: try WorkoutSampleCodec.encode(samples),
                             status: .recording)
        }
        let second = WorkoutStore(url: url)
        await second.opened()
        #expect(!second.isTemporary)
        let recovered = try #require(await second.recoverable())
        #expect(recovered.0 == summary)
        #expect(try WorkoutSampleCodec.decode(try #require(recovered.1)) == samples)
    }

    /// NFR-04: History of 1,000 workouts from a store file. Logs the time of the launch fetch,
    /// the week grouping and a filter switch (in memory, no refetch).
    @Test func historyOfThousandWorkouts() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutStorePerf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Rower.store")
        await WorkoutStore(url: url).insert(bulk: DemoWorkoutGenerator.bulk(count: 1000, now: Date()))
        let store = WorkoutStore(url: url)
        let clock = ContinuousClock()
        var all: [WorkoutSummary] = []
        let start = clock.now
        all = await store.savedSummaries(filter: .all)
        let fetch = clock.now - start
        var sections: [HistorySection] = []
        let group = clock.measure { sections = HistorySection.group(all) }
        var distance: [HistorySection] = []
        let filter = clock.measure { distance = HistorySection.group(all, type: .distance) }
        print("NFR-04 history: fetch \(fetch), group \(group), filter switch \(filter)")
        #expect(all.count == 1000)
        #expect(sections.reduce(0) { $0 + $1.items.count } == 1000)
        // Every fifth generated workout is a distance workout.
        #expect(distance.reduce(0) { $0 + $1.items.count } == 200)
        let fetchedDistance = await store.savedSummaries(filter: .distance)
        #expect(distance.flatMap(\.items) == fetchedDistance)
    }

    // MARK: - Helpers

    private func workouts() async throws -> [Workout] {
        try ModelContext(await store.container()).fetch(FetchDescriptor<Workout>())
    }

    private func plans() async throws -> [SavedPlan] {
        try ModelContext(await store.container()).fetch(FetchDescriptor<SavedPlan>())
    }
}

/// A summary with whole-second values (exact through the `Double` columns).
func makeSummary(id: UUID = UUID(), start: Date = Date(timeIntervalSince1970: 1_700_000_000),
                 target: SessionTarget? = nil, elapsed: Int, distance: Int = 2_000,
                 targetReached: Bool = false) -> WorkoutSummary {
    WorkoutSummary(
        id: id, startDate: start, target: target, targetReached: targetReached,
        elapsed: .seconds(elapsed), distanceMeters: distance, strokes: distance / 10,
        calories: distance / 20, averagePace: distance > 0 ? .seconds(elapsed * 500 / distance) : nil,
        averageSPM: 24, maxSPM: 28, averageHR: nil, maxHR: nil)
}
