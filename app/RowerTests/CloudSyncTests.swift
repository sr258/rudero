import CloudKit
import Foundation
import RowerKit
import SwiftData
import Testing
@testable import Rower

/// iCloud sync state, store mode and per-device recovery (S10 T1; UC-23 AC2, AC4, AC5; NFR-12).
@MainActor
struct CloudSyncTests {
    private func makeDefaults() -> UserDefaults {
        let name = "CloudSyncTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func temporaryStoreURL() throws -> (URL, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSyncTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, directory.appendingPathComponent("Rower.store"))
    }

    // MARK: - Rules

    @Test func storeUsesCloudKitOnlyWithConsentAndSignedBuild() {
        #expect(CloudSyncRules.storeUsesCloudKit(consent: true, cloudKitEnabled: true))
        #expect(!CloudSyncRules.storeUsesCloudKit(consent: true, cloudKitEnabled: false))
        #expect(!CloudSyncRules.storeUsesCloudKit(consent: false, cloudKitEnabled: true))
        #expect(!CloudSyncRules.storeUsesCloudKit(consent: false, cloudKitEnabled: false))
    }

    @Test func cloudKitEnabledReadsTheStringYes() {
        #expect(CloudSyncRules.cloudKitEnabled(infoValue: "YES"))
        #expect(!CloudSyncRules.cloudKitEnabled(infoValue: "NO"))
        #expect(!CloudSyncRules.cloudKitEnabled(infoValue: "$(CODE_SIGNING_ALLOWED)"))
        #expect(!CloudSyncRules.cloudKitEnabled(infoValue: nil))
        #expect(!CloudSyncRules.cloudKitEnabled(infoValue: true))
    }

    /// The test host is built with `CODE_SIGNING_ALLOWED=NO`, so it reads `NO`.
    @Test func unsignedTestHostDoesNotUseCloudKit() {
        #expect(Bundle.main.object(forInfoDictionaryKey: CloudSyncRules.infoKey) as? String == "NO")
        #expect(!CloudSync.bundleCloudKitEnabled())
    }

    @Test func accountMapping() {
        #expect(CloudAccount(.available) == .available)
        #expect(CloudAccount(.noAccount) == .noAccount)
        #expect(CloudAccount(.restricted) == .noAccount)
        #expect(CloudAccount(.couldNotDetermine) == .unknown)
        #expect(CloudAccount(.temporarilyUnavailable) == .unknown)
    }

    @Test func launchModeFollowsStoredConsent() {
        let defaults = makeDefaults()
        #expect(!CloudSync.storeUsesCloudKitAtLaunch(defaults: defaults, cloudKitEnabled: true))
        defaults.set(true, forKey: CloudSyncKeys.syncEnabled)
        #expect(CloudSync.storeUsesCloudKitAtLaunch(defaults: defaults, cloudKitEnabled: true))
        #expect(!CloudSync.storeUsesCloudKitAtLaunch(defaults: defaults, cloudKitEnabled: false))
    }

    @Test func ownUnsavedKeepsOrderAndIgnoresOtherDevices() {
        let a = UUID(), b = UUID(), c = UUID()
        #expect(RecoveryRules.ownUnsaved([a, b, c], own: [c, a]) == [a, c])
        #expect(RecoveryRules.ownUnsaved([a, b], own: []) == [])
        #expect(RecoveryRules.ownUnsaved([], own: [a]) == [])
    }

    // MARK: - Store configuration (NFR-12)

    @Test func localConfigurationsNeverSync() throws {
        let schema = Schema(versionedSchema: RowerSchemaV4.self)
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let none = String(describing: ModelConfiguration.CloudKitDatabase.none)
        let local = [
            WorkoutDatabase.configuration(schema: schema, inMemory: true, url: nil, cloudKit: false),
            WorkoutDatabase.configuration(schema: schema, inMemory: true, url: nil, cloudKit: true),
            WorkoutDatabase.configuration(schema: schema, inMemory: false, url: url, cloudKit: false),
            WorkoutDatabase.configuration(schema: schema, inMemory: false, url: nil, cloudKit: false),
        ]
        for configuration in local {
            #expect(String(describing: configuration.cloudKitDatabase) == none)
            #expect(configuration.cloudKitContainerIdentifier == nil)
        }
        let synced = WorkoutDatabase.configuration(schema: schema, inMemory: false, url: url, cloudKit: true)
        #expect(String(describing: synced.cloudKitDatabase) != none)
        #expect(String(describing: synced.cloudKitDatabase)
            != String(describing: ModelConfiguration.CloudKitDatabase.automatic))
    }

    @Test func storesOpenLocally() async throws {
        let memory = WorkoutStore(inMemory: true)
        await memory.opened()
        #expect(!memory.usesCloudKit && !memory.cloudKitFailed && !memory.isTemporary)
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = WorkoutStore(url: url)
        await file.opened()
        #expect(!file.usesCloudKit && !file.cloudKitFailed && !file.isTemporary)
        let configurations = await file.container().configurations
        #expect(configurations.allSatisfy { $0.cloudKitContainerIdentifier == nil })
    }

    // MARK: - Reopen

    @Test func reopenKeepsWorkoutsAndPendingCheckpoint() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutStore(url: url, ownIDsDefaults: makeDefaults())
        await store.opened()
        let saved = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 300)
        await store.checkpoint(summary: saved, samplesData: nil, status: .ended)
        await store.save(id: saved.id)
        let running = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 120)
        let checkpoint = Task { await store.checkpoint(summary: running, samplesData: Data([1]), status: .recording) }
        let revision = store.revision
        #expect(await store.reopen(cloudKit: false))
        await checkpoint.value
        #expect(store.revision == revision + 1)
        #expect(!store.usesCloudKit)
        #expect(await store.savedSummaries(filter: .all) == [saved])
        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == running)
        #expect(recovered.1 == Data([1]))
        #expect(await store.savedCount() == 1)
    }

    @Test func reopenOfInMemoryStoreKeepsItsContents() async {
        let store = WorkoutStore(inMemory: true)
        let saved = makeSummary(elapsed: 300)
        await store.checkpoint(summary: saved, samplesData: nil, status: .ended)
        await store.save(id: saved.id)
        #expect(await store.reopen(cloudKit: false))
        #expect(await store.savedSummaries(filter: .all) == [saved])
    }

    @Test func savedCountCountsOnlySavedWorkouts() async {
        let store = WorkoutStore(inMemory: true)
        #expect(await store.savedCount() == 0)
        let first = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 300)
        let second = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 300)
        let unsaved = makeSummary(start: Date(timeIntervalSince1970: 3_000), elapsed: 300)
        for summary in [first, second, unsaved] {
            await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
        }
        await store.save(id: first.id)
        await store.save(id: second.id)
        #expect(await store.savedCount() == 2)
    }

    // MARK: - Per-device recovery (S10 Decision 8)

    /// Writes workouts directly into the store file, like an import from another device.
    private func insertForeign(_ summaries: [WorkoutSummary], url: URL) throws {
        let schema = Schema(versionedSchema: RowerSchemaV4.self)
        let container = try ModelContainer(for: schema, migrationPlan: RowerMigrationPlan.self,
                                           configurations: [ModelConfiguration(schema: schema, url: url,
                                                                               cloudKitDatabase: .none)])
        let context = ModelContext(container)
        for summary in summaries {
            let workout = Workout()
            context.insert(workout)
            workout.update(from: summary)
            workout.status = .recording
        }
        try context.save()
    }

    @Test func recoveryIgnoresAndKeepsOtherDevicesUnsavedWorkouts() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = makeDefaults()
        defaults.set([String](), forKey: RecoveryRules.ownIDsKey)
        let foreign = makeSummary(start: Date(timeIntervalSince1970: 5_000), elapsed: 300)
        let foreignOld = makeSummary(start: Date(timeIntervalSince1970: 500), elapsed: 300)
        try insertForeign([foreign, foreignOld], url: url)

        let store = WorkoutStore(url: url, ownIDsDefaults: defaults)
        await store.opened()
        #expect(await store.recoverable() == nil)
        let own = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 120)
        let ownOld = makeSummary(start: Date(timeIntervalSince1970: 900), elapsed: 120)
        await store.checkpoint(summary: ownOld, samplesData: nil, status: .ended)
        await store.checkpoint(summary: own, samplesData: nil, status: .recording)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [own.id, ownOld.id])

        // The foreign workout is newer, but only the own one is offered; the older own one is
        // deleted, the foreign ones stay.
        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == own)
        let ids = Set(try ModelContext(await store.container()).fetch(FetchDescriptor<Workout>()).map(\.id))
        #expect(ids == [foreign.id, foreignOld.id, own.id])
        #expect(RecoveryRules.storedOwnIDs(defaults) == [own.id])
    }

    @Test func ownIDsFollowCheckpointSaveDiscardAndDeleteAll() async throws {
        let defaults = makeDefaults()
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutStore(url: url, ownIDsDefaults: defaults)
        let kept = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 300)
        let discarded = makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 300)
        await store.checkpoint(summary: kept, samplesData: nil, status: .recording)
        await store.checkpoint(summary: discarded, samplesData: nil, status: .recording)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [kept.id, discarded.id])
        await store.save(id: kept.id)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [discarded.id])
        await store.discard(id: discarded.id)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [])
        let another = makeSummary(start: Date(timeIntervalSince1970: 3_000), elapsed: 300)
        await store.checkpoint(summary: another, samplesData: nil, status: .ended)
        try await store.deleteAll()
        #expect(RecoveryRules.storedOwnIDs(defaults) == [])
    }

    /// First launch with S10: without `recording.ownIDs`, every unsaved workout in the store is
    /// adopted as this device's own (and an empty set is stored when there is none).
    @Test func missingOwnIDsAdoptsUnsavedWorkoutsOnce() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let unsaved = makeSummary(start: Date(timeIntervalSince1970: 1_000), elapsed: 120)
        try insertForeign([unsaved], url: url)
        let defaults = makeDefaults()
        let store = WorkoutStore(url: url, ownIDsDefaults: defaults)
        let recovered = try #require(await store.recoverable())
        #expect(recovered.0 == unsaved)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [unsaved.id])

        let (emptyDirectory, emptyURL) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: emptyDirectory) }
        let emptyDefaults = makeDefaults()
        let empty = WorkoutStore(url: emptyURL, ownIDsDefaults: emptyDefaults)
        #expect(await empty.recoverable() == nil)
        #expect(RecoveryRules.storedOwnIDs(emptyDefaults) == [])
        // Later unsaved workouts of other devices are not adopted any more.
        try insertForeign([makeSummary(start: Date(timeIntervalSince1970: 2_000), elapsed: 120)], url: emptyURL)
        let relaunched = WorkoutStore(url: emptyURL, ownIDsDefaults: emptyDefaults)
        #expect(await relaunched.recoverable() == nil)
    }

    // MARK: - Consent (UC-23 AC2, AC3)

    @Test func enableStoresConsentInUnsignedBuildAndStoreStaysLocal() async throws {
        let defaults = makeDefaults()
        let store = WorkoutStore(inMemory: true)
        let sync = CloudSync(store: store, defaults: defaults, cloudKitEnabled: false)
        var started = 0, stopped = 0
        sync.mirrorStart = { started += 1 }
        sync.mirrorStop = { stopped += 1 }
        #expect(!sync.isOn && sync.consentDate == nil)
        await sync.refreshAccount()
        #expect(sync.account == .unsupportedBuild)

        #expect(await sync.setEnabled(true))
        #expect(sync.isOn)
        #expect(defaults.bool(forKey: CloudSyncKeys.syncEnabled))
        let date = try #require(defaults.object(forKey: CloudSyncKeys.consentDate) as? Date)
        #expect(sync.consentDate == date)
        #expect(!store.usesCloudKit)
        #expect(started == 1)

        #expect(await sync.setEnabled(false))
        #expect(!sync.isOn)
        #expect(!defaults.bool(forKey: CloudSyncKeys.syncEnabled))
        #expect(defaults.object(forKey: CloudSyncKeys.consentDate) as? Date == date)
        #expect(stopped == 1)

        let relaunched = CloudSync(store: store, defaults: defaults, cloudKitEnabled: false)
        #expect(!relaunched.isOn)
        #expect(relaunched.consentDate == date)
    }

    @Test func startReportsNoLaunchErrorForLocalStore() async {
        let defaults = makeDefaults()
        defaults.set(true, forKey: CloudSyncKeys.syncEnabled)
        let sync = CloudSync(store: WorkoutStore(inMemory: true), defaults: defaults, cloudKitEnabled: false)
        var started = 0
        sync.mirrorStart = { started += 1 }
        await sync.start()
        #expect(sync.isOn)
        #expect(!sync.launchError)
        #expect(sync.account == .unsupportedBuild)
        #expect(started == 0)
    }

    // MARK: - Upload problem (S10 F1)

    private static func partialFailure(_ codes: [CKError.Code]) -> CKError {
        var byID: [AnyHashable: Error] = [:]
        for (index, code) in codes.enumerated() {
            byID[CKRecord.ID(recordName: "r\(index)")] = CKError(code)
        }
        return CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: byID])
    }

    @Test func quotaExceededIsFoundDirectlyInPartialFailuresAndUnderlying() {
        #expect(CloudSyncRules.isQuotaExceeded(CKError(.quotaExceeded)))
        #expect(CloudSyncRules.isQuotaExceeded(Self.partialFailure([.quotaExceeded])))
        #expect(CloudSyncRules.isQuotaExceeded(Self.partialFailure([.batchRequestFailed, .quotaExceeded])))
        #expect(!CloudSyncRules.isQuotaExceeded(Self.partialFailure([.batchRequestFailed, .serverRecordChanged])))
        #expect(!CloudSyncRules.isQuotaExceeded(CKError(.networkUnavailable)))
        #expect(!CloudSyncRules.isQuotaExceeded(nil))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_400,
                              userInfo: [NSUnderlyingErrorKey: Self.partialFailure([.quotaExceeded])])
        #expect(CloudSyncRules.isQuotaExceeded(wrapped))
        #expect(!CloudSyncRules.isQuotaExceeded(NSError(domain: NSCocoaErrorDomain, code: 134_400)))
    }

    @Test func eventValuesCarryDomainCodeAndQuota() {
        let event = CloudSyncEvent(kind: .export, succeeded: false, error: Self.partialFailure([.quotaExceeded]))
        #expect(event.errorDomain == CKErrorDomain)
        #expect(event.errorCode == CKError.Code.partialFailure.rawValue)
        #expect(event.quotaExceeded)
        let ok = CloudSyncEvent(kind: .export, succeeded: true)
        #expect(ok.errorDomain == nil && ok.errorCode == nil && !ok.quotaExceeded)
    }

    @Test func uploadProblemRule() {
        let quotaExport = CloudSyncEvent(kind: .export, succeeded: false, error: Self.partialFailure([.quotaExceeded]))
        let quotaSetup = CloudSyncEvent(kind: .setup, succeeded: false, error: CKError(.quotaExceeded))
        let okExport = CloudSyncEvent(kind: .export, succeeded: true)
        let okImport = CloudSyncEvent(kind: .import, succeeded: true)
        let otherFailure = CloudSyncEvent(kind: .export, succeeded: false, error: CKError(.networkUnavailable))
        let started = CloudSyncEvent(kind: .export, finished: false, succeeded: false)

        #expect(CloudSyncRules.uploadProblem(after: quotaExport, current: nil) == .quotaExceeded)
        #expect(CloudSyncRules.uploadProblem(after: quotaSetup, current: nil) == .quotaExceeded)
        // A later successful export clears it; an import or another failure does not.
        #expect(CloudSyncRules.uploadProblem(after: okExport, current: .quotaExceeded) == nil)
        #expect(CloudSyncRules.uploadProblem(after: okImport, current: .quotaExceeded) == .quotaExceeded)
        #expect(CloudSyncRules.uploadProblem(after: otherFailure, current: .quotaExceeded) == .quotaExceeded)
        #expect(CloudSyncRules.uploadProblem(after: otherFailure, current: nil) == nil)
        // The "started" notification of an event changes nothing.
        #expect(CloudSyncRules.uploadProblem(after: started, current: .quotaExceeded) == .quotaExceeded)
        #expect(CloudSyncRules.uploadProblem(after: okImport, current: nil) == nil)
    }

    @Test func eventsAreIgnoredWhileTheStoreRunsLocally() async {
        let store = WorkoutStore(inMemory: true)
        let sync = CloudSync(store: store, defaults: makeDefaults(), cloudKitEnabled: false)
        await store.opened()
        sync.handle(CloudSyncEvent(kind: .export, succeeded: false, error: CKError(.quotaExceeded)))
        #expect(sync.uploadProblem == nil)
    }

    @Test func turningOffAndWipingClearTheUploadProblem() async {
        let store = WorkoutStore(inMemory: true)
        let sync = CloudSync(store: store, defaults: makeDefaults(), cloudKitEnabled: false)
        #expect(await sync.setEnabled(true))
        sync.uploadProblem = .quotaExceeded
        #expect(await sync.setEnabled(false))
        #expect(sync.uploadProblem == nil)
        sync.uploadProblem = .quotaExceeded
        sync.resetAfterWipe()
        #expect(sync.uploadProblem == nil)
    }
}
