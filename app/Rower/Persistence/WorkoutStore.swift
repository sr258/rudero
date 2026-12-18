import CoreData
import Foundation
import Observation
import os
import RowerKit
import SQLite3
import SwiftData

/// The face of the workout database for the main actor (S04 Decision 10, NFR-24). Views and
/// the session work with `WorkoutSummary` values and raw sample data; every SwiftData access
/// runs in `WorkoutDatabase`, a `ModelActor` off the main actor, and the store file is opened
/// there too. This object keeps the `revision` the lists refetch on and talks to Apple Health.
@MainActor @Observable
final class WorkoutStore {
    /// Bumped on save, delete, seeding and plan changes so History and plan lists refetch.
    private(set) var revision = 0
    /// The on-disk store could not be opened; workouts live in memory only (Decision 11).
    private(set) var isTemporary = false
    /// The open store mirrors to the private iCloud database (S10 Decision 3).
    private(set) var usesCloudKit = false
    /// Opening with CloudKit failed and the store opened locally instead (S10 Decision 3).
    private(set) var cloudKitFailed = false

    /// Opens the database off the main actor; every operation awaits it. Replaced by `reopen`
    /// (S10 Decision 6), so nothing may keep a `WorkoutDatabase` beyond one operation.
    @ObservationIgnored private var opening: Task<WorkoutDatabase.Opened, Never>
    @ObservationIgnored private let inMemory: Bool
    @ObservationIgnored private let url: URL?
    /// Dominant level per saved counting workout (`nil`: no level), filled by `dominantLevels()`.
    /// Cleared synchronously by every change that removes or replaces workouts.
    @ObservationIgnored private(set) var levelCache: [UUID: Int?] = [:]
    /// Bumped with every clear, so a load that started before it does not refill the cache.
    @ObservationIgnored private var levelCacheGeneration = 0
    /// Apple Health side of save and delete (S06c Decision 9); `nil` in tests unless set.
    @ObservationIgnored var health: HealthSync?
    /// Removes the store files for a local wipe (S10 F5); tests replace it to simulate a failure.
    @ObservationIgnored var removeStoreFiles: @Sendable (URL) throws -> [String] = {
        try WorkoutDatabase.removeStoreFiles(at: $0)
    }
    /// Where the ids of this device's unsaved workouts are kept (`recording.ownIDs`, S10
    /// Decision 8); `nil` keeps them in memory only, like the store of a test or a UI test.
    @ObservationIgnored private let ownIDsDefaults: UserDefaults?
    /// This device's unsaved workouts; `nil` until loaded or adopted (`loadOwnIDs`).
    @ObservationIgnored private var ownIDs: Set<UUID>?
    @ObservationIgnored private var ownIDsLoading: Task<Void, Never>?
    /// Remote change coalescing (S10 Decision 7).
    @ObservationIgnored private var remoteBumpPending = false
    @ObservationIgnored private var lastRemoteBump = Date.distantPast
    /// `nonisolated(unsafe)`: written once in `init`, read only in the nonisolated `deinit`
    /// (an isolated deinit needs iOS 18.4); the token itself is never shared otherwise.
    @ObservationIgnored nonisolated(unsafe) private var remoteChangeObserver: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - inMemory: nothing is written to disk (UI tests, previews).
    ///   - url: store file location; `nil` uses the default location. Tests pass a temp file.
    ///   - cloudKit: mirror to the private iCloud database. Callers pass
    ///     `CloudSyncRules.storeUsesCloudKit(...)`; ignored for in-memory stores.
    ///   - ownIDsDefaults: where `recording.ownIDs` lives; by default the standard defaults for
    ///     the app's own store file, in memory for in-memory and test stores.
    init(inMemory: Bool = false, url: URL? = nil, cloudKit: Bool = false,
         ownIDsDefaults: UserDefaults? = nil) {
        self.inMemory = inMemory
        self.url = url
        self.ownIDsDefaults = ownIDsDefaults ?? ((inMemory || url != nil) ? nil : .standard)
        let opening = Self.makeOpening(inMemory: inMemory, url: url, cloudKit: cloudKit, after: nil)
        self.opening = opening
        remoteChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil
        ) { [weak self] _ in
            // Posted on a background queue: hop to the main actor (S09b lesson).
            Task { @MainActor in self?.remoteChange() }
        }
        Task { [weak self] in
            let opened = await opening.value
            self?.apply(opened, of: opening)
        }
    }

    deinit {
        if let remoteChangeObserver { NotificationCenter.default.removeObserver(remoteChangeObserver) }
    }

    /// Opens a database off the main thread, after the old one (`after`) finished its queued work.
    private static func makeOpening(inMemory: Bool, url: URL?, cloudKit: Bool,
                                    after old: Task<WorkoutDatabase.Opened, Never>?)
        -> Task<WorkoutDatabase.Opened, Never> {
        let bundleID = Bundle.main.bundleIdentifier
        let applicationSupport = URL.applicationSupportDirectory
        return Task.detached(priority: .userInitiated) {
            if let old {
                // An empty actor call runs after the work already queued on the old database.
                await old.value.database.drain()
            }
            // Created off the main thread: a `ModelActor` made on the main thread runs its work
            // there. Opening blocks on Core Data, so it runs on a dispatch queue, not on a Swift
            // concurrency thread (S09c Decision 16).
            return await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: LaunchTrace.measure("store open (background)") {
                        WorkoutDatabase.open(inMemory: inMemory, url: url, cloudKit: cloudKit,
                                             applicationSupport: applicationSupport, bundleID: bundleID)
                    })
                }
            }
        }
    }

    /// Takes over the flags of an opened database, unless a later `reopen` replaced it already.
    private func apply(_ opened: WorkoutDatabase.Opened, of task: Task<WorkoutDatabase.Opened, Never>) {
        guard task == opening else { return }
        isTemporary = opened.isTemporary
        usesCloudKit = opened.usesCloudKit
        cloudKitFailed = opened.cloudKitFailed
    }

    /// The database, once it is open.
    func database() async -> WorkoutDatabase {
        await opening.value.database
    }

    /// The container, for the backup's own contexts and tests.
    func container() async -> ModelContainer {
        await database().modelContainer
    }

    /// Returns once the store file is open and `isTemporary` is known (tests, launch).
    func opened() async {
        let task = opening
        apply(await task.value, of: task)
    }

    /// Opens the store file again with or without CloudKit (S10 Decision 6): only on the user's
    /// sync toggle and in Delete all data, never during a session. The new database opens after
    /// the old one finished its queued work; every later call goes to the new one. In-memory
    /// stores stay as they are (a new one would be empty). Returns `false` when CloudKit was
    /// requested and the store fell back to local.
    @discardableResult
    func reopen(cloudKit: Bool) async -> Bool {
        guard !inMemory else { return !cloudKit }
        let task = Self.makeOpening(inMemory: false, url: url, cloudKit: cloudKit, after: opening)
        opening = task
        clearLevelCache()
        let opened = await task.value
        apply(opened, of: task)
        revision += 1
        return opened.usesCloudKit == cloudKit
    }

    /// The app came to the foreground: lists refetch while the store syncs, in case SwiftData
    /// did not post a remote change (S10 Decision 7).
    func sceneBecameActive() {
        if usesCloudKit { revision += 1 }
    }

    /// `NSPersistentStoreRemoteChange` (another device's changes were imported): lists refetch,
    /// at most once per second.
    private func remoteChange() {
        guard usesCloudKit, !remoteBumpPending else { return }
        remoteBumpPending = true
        let wait = max(0, 1 - Date().timeIntervalSince(lastRemoteBump))
        Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let self else { return }
            remoteBumpPending = false
            lastRemoteBump = Date()
            revision += 1
        }
    }

    /// Store location for the default configuration. The unsandboxed Mac app must not use the
    /// shared Application Support root (`default.store` collides with other apps), so it gets
    /// `<Application Support>/<bundle id>/Rower.store`. iOS returns `nil`: the sandboxed default
    /// stays, moving it would orphan existing workouts.
    nonisolated static func defaultStoreURL(platformIsMac: Bool, applicationSupport: URL,
                                            bundleID: String?) -> URL? {
        guard platformIsMac else { return nil }
        return applicationSupport
            .appendingPathComponent(bundleID ?? "de.rettig.rower", isDirectory: true)
            .appendingPathComponent("Rower.store")
    }

    // MARK: - Recording

    /// Inserts or updates the workout with `summary.id` and writes it to disk (UC-16 AC3).
    /// Cooldown samples (ADR 0007): cleared when `summary.cooldown` is `nil`, replaced by a
    /// non-nil `cooldownSamplesData`, otherwise kept (a checkpoint without them never loses them).
    /// An unsaved workout becomes one of this device's own (S10 Decision 8) before it is written.
    func checkpoint(summary: WorkoutSummary, samplesData: Data?, cooldownSamplesData: Data? = nil,
                    status: WorkoutStatus) async {
        await loadOwnIDs()
        if status != .saved { updateOwnIDs { $0.insert(summary.id) } }
        await database().checkpoint(summary: summary, samplesData: samplesData,
                                    cooldownSamplesData: cooldownSamplesData, status: status)
    }

    /// Marks a workout as saved by the user (UC-16 AC2).
    func save(id: UUID) async {
        await loadOwnIDs()
        guard let (summary, data, cooldownData) = await database().save(id: id) else { return }
        updateOwnIDs { $0.remove(id) }
        revision += 1
        health?.workoutSaved(summary: summary, samplesData: data, cooldownSamplesData: cooldownData)
    }

    /// Discards an unsaved workout (UC-16 AC2, UC-08 AC5). Never touches Apple Health.
    func discard(id: UUID) async {
        await loadOwnIDs()
        let removed = await database().remove(id: id)
        updateOwnIDs { $0.remove(id) }
        if removed { revision += 1 }
    }

    /// Deletes a workout (UC-17 AC3), also from Apple Health while the setting is on.
    func delete(id: UUID) async {
        clearLevelCache()
        guard await database().remove(id: id) else { return }
        revision += 1
        health?.workoutDeleted(id: id)
    }

    /// Deletes every workout regardless of status and every saved plan (Delete all data, UC-24 AC1).
    /// Workouts in Apple Health stay there (UC-24 AC2).
    /// Throws when the database could not save; nothing is deleted then.
    func deleteAll() async throws {
        clearLevelCache()
        await loadOwnIDs()
        try await database().deleteAll()
        updateOwnIDs { $0.removeAll() }
        revision += 1
    }

    /// The local wipe ("Reset This Device", local "Delete All Data", S10 F5): the store files are
    /// removed and a fresh local store opens, instead of deleting the objects. Deleting objects in
    /// a file that synced before records the deletions in its persistent history next to the
    /// CloudKit metadata; turning sync on later would export them and erase the data on every other
    /// device. Order: the old database finishes its queued work and is released, its files move
    /// aside and are deleted, the new database opens with `cloudKitDatabase: .none`.
    /// When the files cannot be removed, the old file opens again locally; a store that never used
    /// CloudKit then falls back to deleting the objects, any other one throws and keeps its data.
    /// In-memory and temporary (in-memory fallback) stores never sync: they delete the objects.
    func wipeLocally() async throws {
        await opened()
        guard !inMemory, !isTemporary else {
            try await deleteAll()
            return
        }
        clearLevelCache()
        await loadOwnIDs()
        let released = ReleasedOpening(opening)
        let remove = removeStoreFiles
        let url = self.url
        let bundleID = Bundle.main.bundleIdentifier
        let applicationSupport = URL.applicationSupportDirectory
        let wipe = Task.detached(priority: .userInitiated) { () -> (WorkoutDatabase.Opened, (any Error)?) in
            let storeURL: URL? = await { () async -> URL? in
                guard let old = released.take() else { return nil }
                let database = await old.value.database
                await database.drain()
                return database.storeURL
            }()
            // The old database is no longer referenced here; `opening` points to this wipe.
            let (opened, failure, usedCloudKit) = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    var failure: (any Error)?
                    var usedCloudKit = false
                    if let storeURL {
                        do {
                            let names = try remove(storeURL)
                            WorkoutDatabase.logger.notice("Local wipe removed the store files: \(names.joined(separator: ", "), privacy: .public)")
                        } catch {
                            failure = error
                            usedCloudKit = WorkoutDatabase.hasCloudKitMetadata(at: storeURL)
                            WorkoutDatabase.logger.error("Local wipe could not remove the store files (store used CloudKit: \(usedCloudKit, privacy: .public)): \(String(describing: error), privacy: .public)")
                        }
                    }
                    let opened = WorkoutDatabase.open(inMemory: false, url: url, cloudKit: false,
                                                      applicationSupport: applicationSupport, bundleID: bundleID)
                    continuation.resume(returning: (opened, failure, usedCloudKit))
                }
            }
            guard failure != nil else { return (opened, nil) }
            if usedCloudKit { return (opened, failure) }
            do {
                try await opened.database.deleteAll()
                return (opened, nil)
            } catch {
                return (opened, error)
            }
        }
        let task = Task { await wipe.value.0 }
        opening = task
        let (opened, failure) = await wipe.value
        apply(opened, of: task)
        revision += 1
        if let failure { throw failure }
        updateOwnIDs { $0.removeAll() }
    }

    /// The newest unsaved workout of this device (app killed during a session or on the summary),
    /// with its raw samples. Older own unsaved workouts and ones under 10 s are deleted
    /// (Decision 14). Unsaved workouts of other devices (synced via iCloud) are ignored and never
    /// deleted (S10 Decision 8). A cooldown recorded so far is in `summary.cooldown`; its samples
    /// come from `cooldownSamplesData(id:)`.
    func recoverable() async -> (WorkoutSummary, Data?)? {
        await loadOwnIDs()
        let result = await database().recoverable(own: ownIDs ?? [])
        if !result.deleted.isEmpty { updateOwnIDs { $0.subtract(result.deleted) } }
        return result.workout
    }

    /// Number of saved workouts (the tip note, S10 Decision 15). Demo workouts are not stored.
    func savedCount() async -> Int {
        await database().savedCount()
    }

    /// Loads `recording.ownIDs` once. Without the key (first launch with S10, or a store kept in
    /// memory), every unsaved workout now in the store is adopted as this device's own.
    private func loadOwnIDs() async {
        if ownIDs != nil { return }
        if let loading = ownIDsLoading {
            await loading.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            if let stored = RecoveryRules.storedOwnIDs(ownIDsDefaults) {
                ownIDs = stored
            } else {
                let adopted = Set(await database().unsavedIDs())
                ownIDs = adopted
                ownIDsDefaults?.set(adopted.map(\.uuidString), forKey: RecoveryRules.ownIDsKey)
            }
        }
        ownIDsLoading = task
        await task.value
    }

    /// Changes the own set and writes it when it changed.
    private func updateOwnIDs(_ change: (inout Set<UUID>) -> Void) {
        var ids = ownIDs ?? []
        let before = ids
        change(&ids)
        ownIDs = ids
        guard ids != before || ownIDsDefaults?.object(forKey: RecoveryRules.ownIDsKey) == nil else { return }
        ownIDsDefaults?.set(ids.map(\.uuidString), forKey: RecoveryRules.ownIDsKey)
    }

    // MARK: - History

    /// Saved workouts of one type, newest first; samples are not loaded (UC-17 AC1, AC2).
    /// History fetches `.all` once per `revision` and filters in memory (NFR-04).
    func savedSummaries(filter: WorkoutType) async -> [WorkoutSummary] {
        await database().savedSummaries(filter: filter)
    }

    /// Raw samples of one workout; callers decode with `WorkoutSampleCodec` off the main actor.
    func samplesData(id: UUID) async -> Data? {
        await database().samplesData(id: id)
    }

    /// Raw cooldown samples of one workout (ADR 0007); `nil` without a cooldown. Only Health,
    /// export and the cooldown section read them.
    func cooldownSamplesData(id: UUID) async -> Data? {
        await database().cooldownSamplesData(id: id)
    }

    /// Inserts finished workouts as saved ones in one write (debug seeding, `-seedWorkouts`).
    func insert(bulk workouts: [DemoWorkoutGenerator.Workout]) async {
        await database().insert(bulk: workouts)
        revision += 1
    }

    #if DEBUG
    /// A debug restore replaced the contents on another context (S09 C6): lists refetch.
    func contentsReplaced() {
        clearLevelCache()
        revision += 1
    }
    #endif

    // MARK: - Levels

    /// The level each saved workout with a counting target (time, distance, calories, strokes;
    /// reached) counts under for personal bests (UC-19, Decision 1); workouts without a level are
    /// left out. Only workouts not cached yet are loaded and decoded, off the main actor, so
    /// checkpoints and saves are never blocked.
    func dominantLevels() async -> [UUID: Int] {
        await LaunchTrace.measureAsync("dominant levels") { await loadDominantLevels() }
    }

    private func loadDominantLevels() async -> [UUID: Int] {
        while true {
            let generation = levelCacheGeneration
            let raw = await database().countingSamples(excluding: Set(levelCache.keys))
            let decoded: [UUID: Int?] = raw.isEmpty ? [:] : await Task.detached(priority: .userInitiated) {
                var result: [UUID: Int?] = [:]
                for (id, data) in raw {
                    let level = (try? WorkoutSampleCodec.decode(data)).flatMap { WorkoutLevel.dominant($0) }
                    result.updateValue(level, forKey: id)
                }
                return result
            }.value
            // A delete or restore meanwhile cleared the cache: this result may be stale and the
            // cache incomplete, so load again instead of returning a partial map (Decision 4).
            guard generation == levelCacheGeneration else { continue }
            levelCache.merge(decoded) { _, new in new }
            return levelCache.compactMapValues { $0 }
        }
    }

    /// The same map for the demo examples (their samples are at hand).
    nonisolated static func dominantLevels(of examples: [DemoWorkoutGenerator.Workout]) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for example in examples where BestKey.counts(example.summary.target) {
            if let level = WorkoutLevel.dominant(example.samples) { result[example.summary.id] = level }
        }
        return result
    }

    private func clearLevelCache() {
        levelCache = [:]
        levelCacheGeneration += 1
    }

    // MARK: - Saved intervals

    /// The user's interval workouts, last changed first (UC-10 AC2). Undecodable plans are skipped.
    func savedIntervals() async -> [IntervalWorkout] {
        await database().savedIntervals()
    }

    /// Inserts the workout or updates the saved plan with the same id (UC-10 AC2).
    func saveInterval(_ workout: IntervalWorkout) async {
        if await database().saveInterval(workout) { revision += 1 }
    }

    /// Deletes a saved interval workout (UC-10 AC2).
    func deleteInterval(id: UUID) async {
        if await database().deleteInterval(id: id) { revision += 1 }
    }
}

/// Every SwiftData access of the app (S04 Decision 10, NFR-24): a `ModelActor`, so fetches,
/// inserts and saves run on its own context, off the main actor.
@ModelActor
actor WorkoutDatabase {
    nonisolated static let logger = Logger(subsystem: "de.rettig.rower", category: "WorkoutStore")

    /// An opened database; `isTemporary` when the on-disk store could not be opened and the
    /// workouts live in memory (Decision 11). `cloudKitFailed` when CloudKit was requested and
    /// the store opened locally instead (S10 Decision 3).
    struct Opened: Sendable {
        let database: WorkoutDatabase
        let isTemporary: Bool
        var usesCloudKit = false
        var cloudKitFailed = false
    }

    /// The CloudKit container of the app (S10 Decision 1).
    nonisolated static let cloudKitContainerID = "iCloud.de.rettig.rower"

    /// The configuration of the store. Every configuration names its CloudKit database
    /// explicitly: with the iCloud entitlement the default `.automatic` would sync without
    /// consent (S10 Decision 3, NFR-12). In-memory stores never sync.
    nonisolated static func configuration(schema: Schema, inMemory: Bool, url: URL?,
                                          cloudKit: Bool) -> ModelConfiguration {
        let database: ModelConfiguration.CloudKitDatabase =
            cloudKit && !inMemory ? .private(cloudKitContainerID) : .none
        if inMemory {
            return ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else if let url {
            return ModelConfiguration(schema: schema, url: url, cloudKitDatabase: database)
        } else {
            return ModelConfiguration(schema: schema, cloudKitDatabase: database)
        }
    }

    /// Opens the store (or a fallback) and the database on the calling thread; call it off the
    /// main thread. When opening with CloudKit fails, the same file opens again locally (never in
    /// memory first); when the file cannot be opened at all, the workouts live in memory.
    nonisolated static func open(inMemory: Bool, url: URL?, cloudKit: Bool = false,
                                 applicationSupport: URL, bundleID: String?) -> Opened {
        let schema = Schema(versionedSchema: RowerSchemaV4.self)
        let syncs = cloudKit && !inMemory
        var storeURL = url
        var macFolder: URL?
        if !inMemory, url == nil,
           let macURL = WorkoutStore.defaultStoreURL(platformIsMac: isMac, applicationSupport: applicationSupport,
                                                     bundleID: bundleID) {
            storeURL = macURL
            macFolder = macURL.deletingLastPathComponent()
        }
        let storeConfiguration = configuration(schema: schema, inMemory: inMemory, url: storeURL, cloudKit: syncs)
        do {
            if let macFolder {
                // Never fall back to the shared default location (another app's `default.store`)
                // when the folder cannot be created: the error leads to the in-memory fallback.
                try FileManager.default.createDirectory(at: macFolder, withIntermediateDirectories: true)
            }
            let container = try ModelContainer(for: schema, migrationPlan: RowerMigrationPlan.self,
                                               configurations: [storeConfiguration])
            if syncs {
                logger.notice("Store opened with CloudKit: \(storeConfiguration.url.lastPathComponent, privacy: .public)")
            }
            return Opened(database: WorkoutDatabase(modelContainer: container), isTemporary: false,
                          usesCloudKit: syncs)
        } catch {
            // Never delete or overwrite the store file.
            logger.error("Opening the workout store failed (cloudKit: \(syncs, privacy: .public)): \(String(describing: error), privacy: .public)")
            if syncs {
                let local = open(inMemory: false, url: url, cloudKit: false,
                                 applicationSupport: applicationSupport, bundleID: bundleID)
                return Opened(database: local.database, isTemporary: local.isTemporary,
                              usesCloudKit: false, cloudKitFailed: true)
            }
            // Fall back to memory so the app starts.
            do {
                let container = try ModelContainer(
                    for: schema, migrationPlan: RowerMigrationPlan.self,
                    configurations: [configuration(schema: schema, inMemory: true, url: nil, cloudKit: false)])
                return Opened(database: WorkoutDatabase(modelContainer: container), isTemporary: true)
            } catch {
                fatalError("In-memory workout store failed: \(error)")
            }
        }
    }

    private nonisolated static let isMac: Bool = {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()

    // MARK: - Recording

    func checkpoint(summary: WorkoutSummary, samplesData: Data?, cooldownSamplesData: Data?,
                    status: WorkoutStatus) {
        let workout = fetch(id: summary.id) ?? {
            let new = Workout()
            modelContext.insert(new)
            return new
        }()
        workout.update(from: summary)
        workout.samplesData = samplesData
        if summary.cooldown == nil {
            workout.cooldownSamplesData = nil
        } else if let cooldownSamplesData {
            workout.cooldownSamplesData = cooldownSamplesData
        }
        workout.status = status
        workout.updatedAt = Date()
        persist()
    }

    /// Marks a workout as saved; returns its summary and samples for Apple Health.
    func save(id: UUID) -> (WorkoutSummary, Data?, Data?)? {
        guard let workout = fetch(id: id) else {
            Self.logger.error("Save: workout \(id, privacy: .public) not found")
            return nil
        }
        workout.status = .saved
        workout.updatedAt = Date()
        persist()
        return (workout.summary, workout.samplesData, workout.summary.cooldown == nil ? nil : workout.cooldownSamplesData)
    }

    /// Deletes the workout with `id`; `false` when there is none.
    func remove(id: UUID) -> Bool {
        guard let workout = fetch(id: id) else { return false }
        modelContext.delete(workout)
        persist()
        return true
    }

    func deleteAll() throws {
        for workout in fetch(FetchDescriptor<Workout>()) { modelContext.delete(workout) }
        for plan in fetchPlans(FetchDescriptor<SavedPlan>()) { modelContext.delete(plan) }
        do {
            try modelContext.save()
        } catch {
            Self.logger.error("Delete all failed: \(String(describing: error), privacy: .public)")
            modelContext.rollback()
            throw error
        }
    }

    /// Result of `recoverable(own:)`: the workout to offer and the own ids that were deleted.
    struct Recovery: Sendable {
        var workout: (WorkoutSummary, Data?)?
        var deleted: Set<UUID> = []
    }

    /// The newest of this device's unsaved workouts (`own`); older own ones and a too short newest
    /// one are deleted. Unsaved workouts of other devices are never touched (S10 Decision 8).
    func recoverable(own: Set<UUID>) -> Recovery {
        let saved = WorkoutStatus.saved.rawValue
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.statusRaw != saved },
                                                  sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        descriptor.includePendingChanges = true
        let all = fetch(descriptor)
        let ownIDs = Set(RecoveryRules.ownUnsaved(all.map(\.id), own: own))
        let unsaved = all.filter { ownIDs.contains($0.id) }
        guard let newest = unsaved.first else { return Recovery() }
        var deleted: Set<UUID> = []
        for workout in unsaved.dropFirst() {
            deleted.insert(workout.id)
            modelContext.delete(workout)
        }
        let minimum = Workout.seconds(SessionEngine.minimumDuration)
        guard newest.elapsedSeconds >= minimum else {
            deleted.insert(newest.id)
            modelContext.delete(newest)
            persist()
            return Recovery(deleted: deleted)
        }
        if unsaved.count > 1 { persist() }
        return Recovery(workout: (newest.summary, newest.samplesData), deleted: deleted)
    }

    /// Ids of every workout that is not saved, of any device (the one-time adoption).
    func unsavedIDs() -> [UUID] {
        let saved = WorkoutStatus.saved.rawValue
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.statusRaw != saved })
        descriptor.includePendingChanges = true
        return fetch(descriptor).map(\.id)
    }

    func savedCount() -> Int {
        let saved = WorkoutStatus.saved.rawValue
        do {
            return try modelContext.fetchCount(FetchDescriptor<Workout>(predicate: #Predicate { $0.statusRaw == saved }))
        } catch {
            Self.logger.error("Count failed: \(String(describing: error), privacy: .public)")
            return 0
        }
    }

    /// Returns after the work queued before it (`WorkoutStore.reopen`).
    func drain() {}

    /// The file of the on-disk store; `nil` for in-memory stores.
    nonisolated var storeURL: URL? {
        modelContainer.configurations.first.flatMap { $0.isStoredInMemoryOnly ? nil : $0.url }
    }

    /// Moves the store file, its `-wal`/`-shm` files, the Core Data support folder and the CloudKit
    /// asset folder next to it into a hidden folder and deletes that (S10 F5). When a move fails,
    /// the moved files are put back and the error is thrown, so the store is never half removed.
    /// Returns the names of the removed items.
    nonisolated static func removeStoreFiles(at url: URL) throws -> [String] {
        let manager = FileManager.default
        let directory = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let base = url.deletingPathExtension().lastPathComponent
        let existing = [name, name + "-wal", name + "-shm", ".\(base)_SUPPORT", "ckAssetFiles"].filter {
            manager.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
        let trash = directory.appendingPathComponent(".wiped-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: trash, withIntermediateDirectories: false)
        var moved: [String] = []
        do {
            for item in existing {
                try manager.moveItem(at: directory.appendingPathComponent(item), to: trash.appendingPathComponent(item))
                moved.append(item)
            }
        } catch {
            for item in moved.reversed() {
                try? manager.moveItem(at: trash.appendingPathComponent(item), to: directory.appendingPathComponent(item))
            }
            try? manager.removeItem(at: trash)
            throw error
        }
        do {
            try manager.removeItem(at: trash)
        } catch {
            // The store is gone from its place already; only disk space stays used.
            logger.error("Deleting the moved store files failed: \(String(describing: error), privacy: .public)")
        }
        return existing
    }

    /// The store file has CloudKit mirroring tables (`ANSCK…`), so it was opened with CloudKit at
    /// least once. `true` when the file cannot be read: the caller must then assume it synced.
    nonisolated static func hasCloudKitMetadata(at url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return true }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, "SELECT count(*) FROM sqlite_master WHERE name LIKE 'ANSCK%'",
                                 -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else { return true }
        return sqlite3_column_int(statement, 0) > 0
    }

    // MARK: - History

    func savedSummaries(filter: WorkoutType) -> [WorkoutSummary] {
        let saved = WorkoutStatus.saved.rawValue
        let predicate: Predicate<Workout>
        if filter == .all {
            predicate = #Predicate { $0.statusRaw == saved }
        } else {
            let type = filter.rawValue
            predicate = #Predicate { $0.statusRaw == saved && $0.typeRaw == type }
        }
        let descriptor = FetchDescriptor<Workout>(predicate: predicate,
                                                  sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        return LaunchTrace.measure("saved summaries (background)") {
            let decoder = JSONDecoder()
            return fetch(descriptor).map { $0.summary(decoder: decoder) }
        }
    }

    func samplesData(id: UUID) -> Data? {
        fetch(id: id)?.samplesData
    }

    func cooldownSamplesData(id: UUID) -> Data? {
        fetch(id: id)?.cooldownSamplesData
    }

    /// Raw samples of the saved, reached workouts with a time, distance, calories or strokes target
    /// that are not in `known`; workouts without samples come back with empty data.
    func countingSamples(excluding known: Set<UUID>) -> [(UUID, Data)] {
        let saved = WorkoutStatus.saved.rawValue
        let types = [WorkoutType.time, .distance, .calories, .strokes].map(\.rawValue)
        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.statusRaw == saved && $0.targetReached && types.contains($0.typeRaw) })
        return fetch(descriptor).compactMap { workout in
            known.contains(workout.id) ? nil : (workout.id, workout.samplesData ?? Data())
        }
    }

    func insert(bulk workouts: [DemoWorkoutGenerator.Workout]) {
        for item in workouts {
            let workout = Workout()
            modelContext.insert(workout)
            workout.update(from: item.summary)
            workout.samplesData = item.samples.isEmpty ? nil : try? WorkoutSampleCodec.encode(item.samples)
            workout.cooldownSamplesData = item.cooldownSamples.isEmpty ? nil : try? WorkoutSampleCodec.encode(item.cooldownSamples)
            workout.status = .saved
            workout.updatedAt = Date()
        }
        persist()
    }

    // MARK: - Saved intervals

    func savedIntervals() -> [IntervalWorkout] {
        let kind = SavedPlanKind.intervals.rawValue
        let descriptor = FetchDescriptor<SavedPlan>(predicate: #Predicate { $0.kindRaw == kind },
                                                    sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        let decoder = JSONDecoder()
        return fetchPlans(descriptor).compactMap { plan in
            plan.planData.flatMap { try? decoder.decode(IntervalWorkout.self, from: $0) }
        }
    }

    /// Inserts the workout or updates the saved plan with the same id; `false` when encoding failed.
    func saveInterval(_ workout: IntervalWorkout) -> Bool {
        let data: Data
        do {
            data = try JSONEncoder().encode(workout)
        } catch {
            Self.logger.error("Encoding interval \(workout.id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return false
        }
        let now = Date()
        let plan = fetchPlan(id: workout.id) ?? {
            let new = SavedPlan()
            new.id = workout.id
            new.kindRaw = SavedPlanKind.intervals.rawValue
            new.createdAt = now
            modelContext.insert(new)
            return new
        }()
        plan.name = workout.name
        plan.planData = data
        plan.updatedAt = now
        persist()
        return true
    }

    /// Deletes a saved interval workout; `false` when there is none.
    func deleteInterval(id: UUID) -> Bool {
        guard let plan = fetchPlan(id: id) else { return false }
        modelContext.delete(plan)
        persist()
        return true
    }

    // MARK: - Private

    private func fetchPlan(id: UUID) -> SavedPlan? {
        var descriptor = FetchDescriptor<SavedPlan>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return fetchPlans(descriptor).first
    }

    private func fetchPlans(_ descriptor: FetchDescriptor<SavedPlan>) -> [SavedPlan] {
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            Self.logger.error("Plan fetch failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    private func fetch(id: UUID) -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return fetch(descriptor).first
    }

    private func fetch(_ descriptor: FetchDescriptor<Workout>) -> [Workout] {
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            Self.logger.error("Fetch failed: \(String(describing: error), privacy: .public)")
            return []
        }
    }

    private func persist() {
        do {
            try modelContext.save()
        } catch {
            Self.logger.error("Save failed: \(String(describing: error), privacy: .public)")
        }
    }
}

/// Hands the replaced opening of a local wipe to the wipe task once, so the task can drop it and
/// the old container is released before its files are removed (S10 F5).
/// `@unchecked Sendable`: the only stored state is read and written under `lock`.
private final class ReleasedOpening: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<WorkoutDatabase.Opened, Never>?

    init(_ task: Task<WorkoutDatabase.Opened, Never>) { self.task = task }

    func take() -> Task<WorkoutDatabase.Opened, Never>? {
        lock.withLock {
            defer { task = nil }
            return task
        }
    }
}
