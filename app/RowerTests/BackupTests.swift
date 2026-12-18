#if DEBUG
import Foundation
import RowerKit
import SwiftData
import Testing
@testable import Rower

/// Debug backup (S09 C6): round trip, validation, nothing changes on error.
@MainActor
struct BackupTests {
    let store = WorkoutStore(inMemory: true)
    let suiteName = "BackupTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("BackupTests-\(UUID().uuidString)", isDirectory: true)

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    private func cleanUp() {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: directory)
    }

    private static let plan = IntervalWorkout(name: "Pyramid", repetitions: 4,
                                              work: IntervalPhase(length: .time(seconds: 60), level: 14),
                                              rest: IntervalPhase(length: .time(seconds: 30), level: 4))

    /// The demo examples (with and without samples), one plan and a set of settings keys.
    private func fill() async {
        await store.insert(bulk: DemoWorkoutGenerator.examples(now: Fixtures.referenceDate))
        await store.saveInterval(Self.plan)
        defaults.set(1980, forKey: ProfileKeys.birthYear)
        defaults.set(82.5, forKey: ProfileKeys.weightKg)
        defaults.set("lb", forKey: ProfileKeys.weightUnit)
        defaults.set(false, forKey: Announcer.voiceKey)
        defaults.set(125, forKey: SessionController.fixedPaceKey)
        defaults.set(Data([1, 2, 3]), forKey: SessionController.recentTargetsKey)
        defaults.set(Data([4, 5]), forKey: WeeklyGoalStorage.historyKey)
        defaults.set(false, forKey: WeeklyGoalStorage.showOnHomeKey)
        defaults.set("Remembered", forKey: "rememberedRowerName")
    }

    private func state() async throws -> (workouts: [BackupWorkout], plans: [BackupPlan], settings: [BackupSetting]) {
        let (workouts, plans) = try Backup.snapshot(container: await store.container())
        return (workouts, plans, Backup.settings(from: defaults))
    }

    @Test func roundTripRestoresWorkoutsSamplesPlansAndKeys() async throws {
        defer { cleanUp() }
        await fill()
        let before = try await state()
        let summaries = await store.savedSummaries(filter: .all)
        #expect(before.workouts.count == summaries.count)
        #expect(before.workouts.contains { $0.samplesData != nil })
        #expect(before.settings.count == 8)

        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory,
                                                    now: Fixtures.referenceDate)
        #expect(FileManager.default.fileExists(atPath: export.url.path))
        #expect(export.info.workouts == summaries.count)
        #expect(export.info.plans == 1)

        try await store.deleteAll()
        for key in Backup.keys.keys { defaults.removeObject(forKey: key) }
        #expect(await store.savedSummaries(filter: .all).isEmpty)

        let (file, info) = try await BackupService.read(url: export.url)
        #expect(info == export.info)
        let revision = store.revision
        try await BackupService.restore(file, store: store, defaults: defaults)

        let after = try await state()
        #expect(after.workouts == before.workouts)
        #expect(after.plans == before.plans)
        #expect(after.settings == before.settings)
        #expect(store.revision > revision)
        #expect(await store.savedSummaries(filter: .all) == summaries)
        #expect(await store.savedIntervals() == [Self.plan])
        for summary in summaries {
            let original = before.workouts.first { $0.id == summary.id }?.samplesData
            #expect(await store.samplesData(id: summary.id) == original)
        }
        // Keys outside the backup are left alone.
        #expect(defaults.string(forKey: "rememberedRowerName") == "Remembered")
    }

    /// ADR 0007: the cooldown columns and samples survive export and restore.
    @Test func roundTripKeepsCooldown() async throws {
        defer { cleanUp() }
        var summary = makeSummary(target: .distance(meters: 2_000), elapsed: 480, targetReached: true)
        summary.cooldown = CooldownSummary(elapsed: .seconds(185), distanceMeters: 640, strokes: 58, calories: 31)
        let plain = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 600)
        let cooldownData = try WorkoutSampleCodec.encode([
            WorkoutSample(t: 1, distance: 3, strokes: 1, calories: 0, spm: 18, hr: 140, level: 5, pace: nil),
        ])
        await store.checkpoint(summary: summary, samplesData: nil, cooldownSamplesData: cooldownData, status: .ended)
        await store.save(id: summary.id)
        await store.checkpoint(summary: plain, samplesData: nil, status: .ended)
        await store.save(id: plain.id)

        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory)
        try await store.deleteAll()
        let (file, _) = try await BackupService.read(url: export.url)
        #expect(file.workouts.first { $0.id == summary.id }?.cooldownSeconds == 185)
        #expect(file.workouts.first { $0.id == plain.id }?.cooldownSeconds == nil)
        try await BackupService.restore(file, store: store, defaults: defaults)

        let restored = await store.savedSummaries(filter: .all)
        #expect(Set(restored.map(\.id)) == [summary.id, plain.id])
        #expect(restored.first { $0.id == summary.id } == summary)
        #expect(restored.first { $0.id == plain.id }?.cooldown == nil)
        #expect(await store.cooldownSamplesData(id: summary.id) == cooldownData)
        #expect(await store.cooldownSamplesData(id: plain.id) == nil)
    }

    /// ADR 0008: the estimate columns survive export and restore.
    @Test func roundTripKeepsCalorieEstimate() async throws {
        defer { cleanUp() }
        var summary = makeSummary(target: .calories(50), elapsed: 480, targetReached: true)
        summary.estimatedCalories = 74
        summary.calorieSource = .estimate
        summary.cooldown = CooldownSummary(elapsed: .seconds(185), distanceMeters: 640, strokes: 58,
                                           calories: 31, estimatedCalories: 22)
        await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
        await store.save(id: summary.id)
        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory)
        try await store.deleteAll()
        let (file, _) = try await BackupService.read(url: export.url)
        #expect(file.workouts.first?.estimatedCalories == 74)
        #expect(file.workouts.first?.calorieSourceRaw == "estimate")
        try await BackupService.restore(file, store: store, defaults: defaults)
        #expect(await store.savedSummaries(filter: .all) == [summary])
    }

    /// A backup written before schema V3 (no cooldown keys) still restores, without cooldowns.
    @Test func olderBackupWithoutCooldownFieldsRestores() async throws {
        defer { cleanUp() }
        let summary = makeSummary(target: .time(seconds: 600), elapsed: 600, targetReached: true)
        let id = summary.id.uuidString
        let json = """
        {"format": "de.rettig.rower.backup", "version": 1, "createdAt": 0, "plans": [], "settings": [],
         "workouts": [{"id": "\(id)", "startDate": \(summary.startDate.timeIntervalSinceReferenceDate),
           "statusRaw": "saved", "typeRaw": "time",
           "targetData": "\(try JSONEncoder().encode(summary.target).base64EncodedString())",
           "targetReached": true, "elapsedSeconds": 600, "distanceMeters": 2000, "strokes": \(summary.strokes),
           "calories": \(summary.calories), "averagePaceSeconds": 150, "averageSPM": \(summary.averageSPM ?? 0),
           "maxSPM": \(summary.maxSPM ?? 0), "updatedAt": 0}]}
        """
        let file = try Backup.decode(Data(json.utf8))
        #expect(file.workouts.first?.cooldownSeconds == nil)
        #expect(file.workouts.first?.cooldownSamplesData == nil)
        #expect(file.workouts.first?.estimatedCalories == nil)
        #expect(file.workouts.first?.calorieSourceRaw == nil)
        try await BackupService.restore(file, store: store, defaults: defaults)
        let restored = try #require(await store.savedSummaries(filter: .all).first)
        #expect(restored.id == summary.id)
        #expect(restored.elapsed == .seconds(600))
        #expect(restored.cooldown == nil)
        #expect(restored.estimatedCalories == nil && restored.calorieSource == nil)
    }

    @Test func restoreReplacesExistingDataAndRemovesMissingKeys() async throws {
        defer { cleanUp() }
        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory)
        #expect(export.info.workouts == 0)
        await fill()
        let (file, _) = try await BackupService.read(url: export.url)
        try await BackupService.restore(file, store: store, defaults: defaults)
        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(await store.savedIntervals().isEmpty)
        #expect(Backup.settings(from: defaults).isEmpty)
        #expect(defaults.string(forKey: "rememberedRowerName") == "Remembered")
    }

    @Test func corruptFileChangesNothing() async throws {
        defer { cleanUp() }
        await fill()
        let before = try await state()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("broken.json")
        try Data("{\"format\": \"de.rettig.rower.backup\", \"version\": 1, \"workouts\": [".utf8).write(to: url)
        await #expect(throws: BackupError.notABackup) { try await BackupService.read(url: url) }
        try Data("not json".utf8).write(to: url)
        await #expect(throws: BackupError.notABackup) { try await BackupService.read(url: url) }
        let after = try await state()
        #expect(after.workouts == before.workouts)
        #expect(after.plans == before.plans)
        #expect(after.settings == before.settings)
    }

    @Test func wrongVersionIsRejected() async throws {
        defer { cleanUp() }
        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory)
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: export.url)) as? [String: Any])
        json["version"] = 2
        try JSONSerialization.data(withJSONObject: json).write(to: export.url)
        await #expect(throws: BackupError.unsupportedVersion(2)) { try await BackupService.read(url: export.url) }
    }

    /// A file that decodes but fails validation never reaches the store, also when passed to
    /// `restore` directly.
    @Test func invalidContentChangesNothing() async throws {
        defer { cleanUp() }
        await fill()
        let before = try await state()
        let valid = BackupFile(createdAt: Fixtures.referenceDate, workouts: before.workouts, plans: before.plans,
                               settings: before.settings)
        try Backup.validate(valid)

        var badSamples = valid
        badSamples.workouts[0].samplesData = Data("[{".utf8)
        var duplicate = valid
        duplicate.workouts.append(valid.workouts[0])
        var badStatus = valid
        badStatus.workouts[0].statusRaw = "lost"
        var badPlan = valid
        badPlan.plans[0].planData = Data("{}".utf8)
        var unknownKey = valid
        unknownKey.settings.append(BackupSetting(key: "rememberedRowerID", string: "x"))
        var wrongKind = valid
        wrongKind.settings.append(BackupSetting(key: ProfileKeys.maxHR, string: "180"))
        var twoValues = valid
        twoValues.settings.append(BackupSetting(key: ProfileKeys.restingHR, int: 50, double: 50))

        let invalid = [badSamples, duplicate, badStatus, badPlan, unknownKey, wrongKind, twoValues]
        for file in invalid {
            #expect(throws: BackupError.self) { try Backup.decode(Backup.encode(file)) }
            await #expect(throws: BackupError.self) {
                try await BackupService.restore(file, store: self.store, defaults: self.defaults)
            }
        }
        let after = try await state()
        #expect(after.workouts == before.workouts)
        #expect(after.plans == before.plans)
        #expect(after.settings == before.settings)
    }

    /// A stored workout restore would reject makes the export fail visibly, and no file is
    /// written, so an exported file is always one restore accepts.
    @Test func exportRefusesAFileRestoreWouldReject() async throws {
        defer { cleanUp() }
        await fill()
        let broken = Workout()
        broken.statusRaw = WorkoutStatus.saved.rawValue
        broken.samplesData = Data("[{".utf8)
        let context = ModelContext(await store.container())
        context.insert(broken)
        try context.save()
        await #expect(throws: BackupError.invalidWorkout(broken.id, "unreadable samples")) {
            _ = try await BackupService.export(store: self.store, defaults: self.defaults, directory: self.directory)
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    /// A second export replaces the first one, so temporary backups do not pile up.
    @Test func exportReplacesEarlierExports() async throws {
        defer { cleanUp() }
        let first = try await BackupService.export(store: store, defaults: defaults, directory: directory,
                                                   now: Fixtures.referenceDate)
        let second = try await BackupService.export(store: store, defaults: defaults, directory: directory,
                                                    now: Fixtures.referenceDate.addingTimeInterval(3600))
        #expect(first.url != second.url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [second.url.lastPathComponent])
    }

    /// I-07: the file is in Caches (not tmp), has the encoded size and is shared as a JSON file.
    @Test func exportLivesInCachesAndIsShareableAsJSON() async throws {
        defer { cleanUp() }
        #expect(BackupService.defaultDirectory.path.contains("/Caches/"))
        #expect(BackupService.defaultDirectory.lastPathComponent == "Backups")
        // Never the shared `~/Library/Caches/Backups` of the unsandboxed Mac app (export deletes it).
        #expect(BackupService.defaultDirectory.deletingLastPathComponent().lastPathComponent != "Caches")
        let export = try await BackupService.export(store: store, defaults: defaults, directory: directory)
        let size = try FileManager.default.attributesOfItem(atPath: export.url.path)[.size] as? Int
        #expect(size == export.info.bytes)
    }

    /// `Backup.keys` uses literals (main-actor constants); they must match the app's keys.
    @Test func keysMatchTheAppConstants() {
        let constants = [
            ProfileKeys.birthYear, ProfileKeys.weightKg, ProfileKeys.maxHR, ProfileKeys.restingHR,
            ProfileKeys.weightUnit, ProfileKeys.sex, CalorieSettings.sourceKey, Announcer.phaseSoundKey, Announcer.voiceKey,
            SessionController.lastLevelKey, SessionController.autoPauseKey,
            SessionController.strokeRateSourceKey, SessionController.recentTargetsKey,
            SessionController.fixedPaceKey, StatisticsScreen.periodKey, StatisticsScreen.metricKey,
            ProgramMemory.minutesKey, ProgramMemory.peakKey, WorkoutDetailScreen.axisKey,
            HistoryScreen.filterKey, "live.hero", "live.compactSecondary",
            WeeklyGoalStorage.historyKey, WeeklyGoalStorage.showOnHomeKey,
        ]
        #expect(Set(Backup.keys.keys) == Set(constants))
        #expect(Backup.keys[ProfileKeys.onboardingCompleted] == nil)
        #expect(Backup.keys[HealthSync.enabledKey] == nil)
    }

    @Test func filename() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        #expect(Backup.filename(date: Fixtures.referenceDate, calendar: calendar) == "rower-backup-2026-01-01-0800.json")
    }

    @Test func confirmationNamesTheReplacement() {
        let text = BackupTexts.confirmMessage(Fixtures.backupInfo)
        #expect(text.hasPrefix("Replaces all data on this device."))
        #expect(text.contains("312 workouts (298 with samples), 4 plans, 14 settings"))
        #expect(!BackupPhase.idle.isBusy && BackupPhase.restoring.isBusy && BackupPhase.exporting.isBusy)
    }
}
#endif
