#if DEBUG
import Foundation
import OSLog
import RowerKit
import SwiftData

// Debug backup (S09 C6): export every saved workout (with samples), every saved plan and the
// app's settings keys to one versioned JSON file, and restore such a file. Debug builds only.
// Restore decodes and validates the whole file before anything changes; the store contents
// are replaced in one save on a background context, the settings keys only after that save
// succeeded. Apple Health is never touched.

/// One backup file. Dates use the default `JSONEncoder` strategy, so they round-trip exactly.
struct BackupFile: Codable, Equatable, Sendable {
    static let marker = "de.rettig.rower.backup"
    static let currentVersion = 1

    var format = Self.marker
    var version = Self.currentVersion
    var createdAt: Date
    var workouts: [BackupWorkout]
    var plans: [BackupPlan]
    var settings: [BackupSetting]
}

/// Every stored column of a `Workout`; `samplesData` is the raw `WorkoutSampleCodec` JSON.
struct BackupWorkout: Codable, Equatable, Sendable {
    var id: UUID
    var startDate: Date
    var statusRaw: String
    var typeRaw: String
    var targetData: Data?
    var targetReached: Bool
    var elapsedSeconds: Double
    var distanceMeters: Int
    var strokes: Int
    var calories: Int
    var averagePaceSeconds: Double?
    var averageSPM: Int?
    var maxSPM: Int?
    var averageHR: Int?
    var maxHR: Int?
    var samplesData: Data?
    var updatedAt: Date
    /// Cooldown columns (schema V3, ADR 0007); absent in older backups, which restore as
    /// workouts without a cooldown. `cooldownSeconds == nil` means no cooldown.
    var cooldownSeconds: Double? = nil
    var cooldownDistanceMeters: Int? = nil
    var cooldownStrokes: Int? = nil
    var cooldownCalories: Int? = nil
    var cooldownSamplesData: Data? = nil
    /// Calorie estimate columns (schema V4, ADR 0008); absent in older backups.
    var estimatedCalories: Int? = nil
    var cooldownEstimatedCalories: Int? = nil
    var calorieSourceRaw: String? = nil
}

/// Every stored column of a `SavedPlan`.
struct BackupPlan: Codable, Equatable, Sendable {
    var id: UUID
    var kindRaw: String
    var name: String
    var planData: Data?
    var createdAt: Date
    var updatedAt: Date
}

/// One `UserDefaults` value; exactly one of the value fields is set, matching the key's kind.
struct BackupSetting: Codable, Equatable, Sendable {
    var key: String
    var bool: Bool?
    var int: Int?
    var double: Double?
    var string: String?
    var data: Data?

    var kind: BackupSettingKind? {
        let set: [BackupSettingKind] = [bool.map { _ in .bool }, int.map { _ in .int },
                                        double.map { _ in .double }, string.map { _ in .string },
                                        data.map { _ in .data }].compactMap { $0 }
        return set.count == 1 ? set[0] : nil
    }
}

enum BackupSettingKind: Sendable {
    case bool, int, double, string, data
}

/// Why a backup could not be read, written or restored. Debug tool: English, verbatim.
enum BackupError: Error, Equatable, CustomStringConvertible {
    case unreadable(String)
    case notABackup
    case unsupportedVersion(Int)
    case duplicateWorkout(UUID)
    case invalidWorkout(UUID, String)
    case duplicatePlan(UUID)
    case invalidPlan(UUID, String)
    case invalidSetting(String)
    case storeFailed(String)

    var description: String {
        switch self {
        case .unreadable(let reason): "The file could not be read as a Rower backup (\(reason))."
        case .notABackup: "The file is not a Rower backup."
        case .unsupportedVersion(let version):
            "Backup format version \(version) is not supported (this build reads version \(BackupFile.currentVersion))."
        case .duplicateWorkout(let id): "Workout \(id) appears twice."
        case .invalidWorkout(let id, let reason): "Workout \(id): \(reason)."
        case .duplicatePlan(let id): "Plan \(id) appears twice."
        case .invalidPlan(let id, let reason): "Plan \(id): \(reason)."
        case .invalidSetting(let key): "Setting \"\(key)\" is unknown or has the wrong type."
        case .storeFailed(let reason): "Writing the workout store failed (\(reason)). Nothing was changed."
        }
    }
}

/// Counts shown before a restore and after an export.
struct BackupInfo: Equatable, Sendable {
    var createdAt: Date
    var workouts: Int
    var samples: Int
    var plans: Int
    var settings: Int
    var bytes: Int

    init(createdAt: Date, workouts: Int, samples: Int, plans: Int, settings: Int, bytes: Int) {
        self.createdAt = createdAt
        self.workouts = workouts
        self.samples = samples
        self.plans = plans
        self.settings = settings
        self.bytes = bytes
    }

    init(_ file: BackupFile, bytes: Int) {
        self.init(createdAt: file.createdAt, workouts: file.workouts.count,
                  samples: file.workouts.filter { $0.samplesData != nil }.count,
                  plans: file.plans.count, settings: file.settings.count, bytes: bytes)
    }
}

enum Backup {
    /// The `UserDefaults` keys a backup carries: profile, settings, weekly goal, recent targets,
    /// fixed pace and remembered choices. Not included: remembered devices (bound to this
    /// device's Bluetooth identifiers), the onboarding flag and the Apple Health keys.
    /// Literal strings because the owning types are main-actor isolated; `BackupTests` checks
    /// them against the constants.
    static let keys: [String: BackupSettingKind] = [
        "profile.birthYear": .int,
        "profile.weightKg": .double,
        "profile.maxHR": .int,
        "profile.restingHR": .int,
        "profile.weightUnit": .string,
        "profile.sex": .string,
        "calories.source": .string,
        "announce.phaseSound": .bool,
        "announce.voice": .bool,
        "session.lastLevel": .int,
        "session.autoPause": .bool,
        "session.strokeRateSource": .string,
        "session.recentTargets": .data,
        "ghost.fixedPace": .int,
        "statistics.period": .string,
        "statistics.metric": .string,
        "program.minutes": .int,
        "program.peak": .int,
        "history.chartAxis": .string,
        "history.filter": .string,
        "live.hero": .string,
        "live.compactSecondary": .string,
        "weeklyGoal.history": .data,
        "weeklyGoal.showOnHome": .bool,
    ]

    /// `rower-backup-2026-11-28-1405.json` (local time).
    static func filename(date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "rower-backup-%04d-%02d-%02d-%02d%02d.json",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: - Settings

    /// The backed-up keys present in `defaults`, sorted by key.
    static func settings(from defaults: UserDefaults) -> [BackupSetting] {
        keys.keys.sorted().compactMap { key in
            guard defaults.object(forKey: key) != nil, let kind = keys[key] else { return nil }
            var setting = BackupSetting(key: key)
            switch kind {
            case .bool: setting.bool = defaults.bool(forKey: key)
            case .int: setting.int = defaults.integer(forKey: key)
            case .double: setting.double = defaults.double(forKey: key)
            case .string:
                guard let value = defaults.string(forKey: key) else { return nil }
                setting.string = value
            case .data:
                guard let value = defaults.data(forKey: key) else { return nil }
                setting.data = value
            }
            return setting
        }
    }

    /// Replaces the backed-up keys: keys in `settings` are written, the others removed.
    static func apply(_ settings: [BackupSetting], to defaults: UserDefaults) {
        let byKey = Dictionary(settings.map { ($0.key, $0) }, uniquingKeysWith: { $1 })
        for key in keys.keys {
            guard let setting = byKey[key] else {
                defaults.removeObject(forKey: key)
                continue
            }
            if let value = setting.bool { defaults.set(value, forKey: key) }
            if let value = setting.int { defaults.set(value, forKey: key) }
            if let value = setting.double { defaults.set(value, forKey: key) }
            if let value = setting.string { defaults.set(value, forKey: key) }
            if let value = setting.data { defaults.set(value, forKey: key) }
        }
    }

    // MARK: - Encoding and validation

    static func encode(_ file: BackupFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    /// Decodes and fully validates a backup; throws without side effects. The whole document is
    /// parsed once; only a failed decode parses the header to tell "not a backup" and "other
    /// version" apart from a damaged backup.
    static func decode(_ data: Data) throws -> BackupFile {
        let file: BackupFile
        do {
            file = try JSONDecoder().decode(BackupFile.self, from: data)
        } catch {
            struct Header: Decodable {
                var format: String?
                var version: Int?
            }
            guard let header = try? JSONDecoder().decode(Header.self, from: data),
                  header.format == BackupFile.marker, let version = header.version else {
                throw BackupError.notABackup
            }
            guard version == BackupFile.currentVersion else { throw BackupError.unsupportedVersion(version) }
            throw BackupError.unreadable(String(describing: error))
        }
        try validate(file)
        return file
    }

    /// Every workout and plan must be one the app can read back: known status, type and kind,
    /// decodable target, samples and plan; unique ids; known settings keys of the right kind.
    static func validate(_ file: BackupFile) throws {
        guard file.format == BackupFile.marker else { throw BackupError.notABackup }
        guard file.version == BackupFile.currentVersion else { throw BackupError.unsupportedVersion(file.version) }
        let decoder = JSONDecoder()
        var workoutIDs = Set<UUID>()
        for workout in file.workouts {
            guard workoutIDs.insert(workout.id).inserted else { throw BackupError.duplicateWorkout(workout.id) }
            guard WorkoutStatus(rawValue: workout.statusRaw) != nil else {
                throw BackupError.invalidWorkout(workout.id, "unknown status \(workout.statusRaw)")
            }
            guard WorkoutType(rawValue: workout.typeRaw) != nil else {
                throw BackupError.invalidWorkout(workout.id, "unknown type \(workout.typeRaw)")
            }
            if let data = workout.targetData, (try? decoder.decode(SessionTarget.self, from: data)) == nil {
                throw BackupError.invalidWorkout(workout.id, "unreadable target")
            }
            if let data = workout.samplesData, (try? WorkoutSampleCodec.decode(data)) == nil {
                throw BackupError.invalidWorkout(workout.id, "unreadable samples")
            }
            if let data = workout.cooldownSamplesData, (try? WorkoutSampleCodec.decode(data)) == nil {
                throw BackupError.invalidWorkout(workout.id, "unreadable cooldown samples")
            }
        }
        var planIDs = Set<UUID>()
        for plan in file.plans {
            guard planIDs.insert(plan.id).inserted else { throw BackupError.duplicatePlan(plan.id) }
            guard let kind = SavedPlanKind(rawValue: plan.kindRaw) else {
                throw BackupError.invalidPlan(plan.id, "unknown kind \(plan.kindRaw)")
            }
            switch kind {
            case .intervals:
                guard let data = plan.planData, (try? decoder.decode(IntervalWorkout.self, from: data)) != nil else {
                    throw BackupError.invalidPlan(plan.id, "unreadable interval workout")
                }
            }
        }
        var settingKeys = Set<String>()
        for setting in file.settings {
            guard settingKeys.insert(setting.key).inserted, let expected = keys[setting.key],
                  setting.kind == expected else {
                throw BackupError.invalidSetting(setting.key)
            }
        }
    }

    // MARK: - Store (background context)

    /// Saved workouts (oldest first) and all plans, read on a fresh context of `container`.
    nonisolated static func snapshot(container: ModelContainer) throws -> (workouts: [BackupWorkout], plans: [BackupPlan]) {
        let context = ModelContext(container)
        let saved = WorkoutStatus.saved.rawValue
        let workouts = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.statusRaw == saved }, sortBy: [SortDescriptor(\.startDate)]))
        let plans = try context.fetch(FetchDescriptor<SavedPlan>(sortBy: [SortDescriptor(\.createdAt)]))
        return (workouts.map(BackupWorkout.init), plans.map(BackupPlan.init))
    }

    /// Deletes every workout and plan and inserts the file's, in one save. On a failed save the
    /// context is rolled back, so the store keeps its previous contents.
    nonisolated static func replaceContents(container: ModelContainer, with file: BackupFile) throws {
        try validate(file)
        let context = ModelContext(container)
        context.autosaveEnabled = false
        do {
            for workout in try context.fetch(FetchDescriptor<Workout>()) { context.delete(workout) }
            for plan in try context.fetch(FetchDescriptor<SavedPlan>()) { context.delete(plan) }
            for item in file.workouts {
                let workout = Workout()
                context.insert(workout)
                item.apply(to: workout)
            }
            for item in file.plans {
                let plan = SavedPlan()
                context.insert(plan)
                item.apply(to: plan)
            }
            try context.save()
        } catch {
            context.rollback()
            throw BackupError.storeFailed(String(describing: error))
        }
    }
}

// MARK: - Model mapping

extension BackupWorkout {
    init(_ workout: Workout) {
        self.init(id: workout.id, startDate: workout.startDate, statusRaw: workout.statusRaw,
                  typeRaw: workout.typeRaw, targetData: workout.targetData,
                  targetReached: workout.targetReached, elapsedSeconds: workout.elapsedSeconds,
                  distanceMeters: workout.distanceMeters, strokes: workout.strokes,
                  calories: workout.calories, averagePaceSeconds: workout.averagePaceSeconds,
                  averageSPM: workout.averageSPM, maxSPM: workout.maxSPM, averageHR: workout.averageHR,
                  maxHR: workout.maxHR, samplesData: workout.samplesData, updatedAt: workout.updatedAt,
                  cooldownSeconds: workout.cooldownSeconds,
                  cooldownDistanceMeters: workout.cooldownDistanceMeters,
                  cooldownStrokes: workout.cooldownStrokes, cooldownCalories: workout.cooldownCalories,
                  cooldownSamplesData: workout.cooldownSamplesData,
                  estimatedCalories: workout.estimatedCalories,
                  cooldownEstimatedCalories: workout.cooldownEstimatedCalories,
                  calorieSourceRaw: workout.calorieSourceRaw)
    }

    func apply(to workout: Workout) {
        workout.id = id
        workout.startDate = startDate
        workout.statusRaw = statusRaw
        workout.typeRaw = typeRaw
        workout.targetData = targetData
        workout.targetReached = targetReached
        workout.elapsedSeconds = elapsedSeconds
        workout.distanceMeters = distanceMeters
        workout.strokes = strokes
        workout.calories = calories
        workout.averagePaceSeconds = averagePaceSeconds
        workout.averageSPM = averageSPM
        workout.maxSPM = maxSPM
        workout.averageHR = averageHR
        workout.maxHR = maxHR
        workout.samplesData = samplesData
        workout.updatedAt = updatedAt
        workout.cooldownSeconds = cooldownSeconds
        workout.cooldownDistanceMeters = cooldownDistanceMeters
        workout.cooldownStrokes = cooldownStrokes
        workout.cooldownCalories = cooldownCalories
        workout.cooldownSamplesData = cooldownSamplesData
        workout.estimatedCalories = estimatedCalories
        workout.cooldownEstimatedCalories = cooldownEstimatedCalories
        workout.calorieSourceRaw = calorieSourceRaw
    }
}

extension BackupPlan {
    init(_ plan: SavedPlan) {
        self.init(id: plan.id, kindRaw: plan.kindRaw, name: plan.name, planData: plan.planData,
                  createdAt: plan.createdAt, updatedAt: plan.updatedAt)
    }

    func apply(to plan: SavedPlan) {
        plan.id = id
        plan.kindRaw = kindRaw
        plan.name = name
        plan.planData = planData
        plan.createdAt = createdAt
        plan.updatedAt = updatedAt
    }
}

// MARK: - App-facing operations

/// Export and restore for the Developer section. Heavy work (fetch, encode, validate, file I/O,
/// store write) runs in detached tasks; the main actor only reads/writes the settings keys and
/// bumps the store revision.
@MainActor
enum BackupService {
    struct Export: Equatable, Sendable {
        var url: URL
        var info: BackupInfo
    }

    /// `Caches/<bundle id>/Backups`: a plain file URL in `tmp` made the share sheet's LaunchServices
    /// lookup fail on first use (I-07, error -10814). The bundle-id folder matters on macOS, where
    /// the unsandboxed app's Caches is `~/Library/Caches` and `export` deletes this directory.
    static var defaultDirectory: URL {
        URL.cachesDirectory
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "de.rettig.rower", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
    }

    nonisolated static let log = Logger(subsystem: "de.rettig.rower", category: "Backup")

    /// Writes the backup to `directory` (replacing earlier exports there) and returns its
    /// location. The encoded bytes are decoded and validated again like a restore does, so every
    /// exported file is one that restore accepts. The fetched models and the in-memory file are
    /// released before that check to keep the peak memory near two file sizes (iPad 6: 2 GB).
    static func export(store: WorkoutStore, defaults: UserDefaults, directory: URL,
                       now: Date = Date()) async throws -> Export {
        let settings = Backup.settings(from: defaults)
        let container = await store.container()
        let url = directory.appendingPathComponent(Backup.filename(date: now))
        let started = ContinuousClock.now
        return try await Task.detached(priority: .userInitiated) {
            let (data, info) = try autoreleasepool {
                let (workouts, plans) = try Backup.snapshot(container: container)
                let file = BackupFile(createdAt: now, workouts: workouts, plans: plans, settings: settings)
                let data = try Backup.encode(file)
                return (data, BackupInfo(file, bytes: data.count))
            }
            guard try autoreleasepool(invoking: { try BackupInfo(Backup.decode(data), bytes: data.count) }) == info else {
                throw BackupError.unreadable("the written file does not read back with the same contents")
            }
            do {
                try? FileManager.default.removeItem(at: directory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                let written = started.duration(to: .now)
                let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int
                guard size == data.count else {
                    throw BackupError.unreadable("the written file has \(size ?? -1) bytes, expected \(data.count)")
                }
                let ms = Int(written / .milliseconds(1)), verified = Int(started.duration(to: .now) / .milliseconds(1))
                log.info("export written: \(ms) ms, \(data.count) bytes; verified: \(verified) ms total")
            } catch let error as BackupError {
                throw error
            } catch {
                throw BackupError.unreadable(String(describing: error))
            }
            return Export(url: url, info: info)
        }.value
    }

    /// Reads and validates a picked file (security-scoped URLs from the file importer).
    static func read(url: URL) async throws -> (file: BackupFile, info: BackupInfo) {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data: Data
            do {
                data = try Data(contentsOf: url, options: .mappedIfSafe)
            } catch {
                throw BackupError.unreadable(String(describing: error))
            }
            let file = try Backup.decode(data)
            return (file, BackupInfo(file, bytes: data.count))
        }.value
    }

    /// Replaces store contents, then the settings keys. Nothing changes when the store write fails.
    static func restore(_ file: BackupFile, store: WorkoutStore, defaults: UserDefaults) async throws {
        let container = await store.container()
        try await Task.detached(priority: .userInitiated) {
            try Backup.replaceContents(container: container, with: file)
        }.value
        Backup.apply(file.settings, to: defaults)
        store.contentsReplaced()
    }
}
#endif
