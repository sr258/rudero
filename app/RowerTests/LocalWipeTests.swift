import Foundation
import RowerKit
import SQLite3
import Testing
@testable import Rower

/// The local wipe replaces the store files instead of deleting objects (S10 F5): deletions in a
/// file that synced before would be exported when sync is turned on again.
@MainActor
struct LocalWipeTests {
    private func temporaryStoreURL() throws -> (URL, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalWipeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory, directory.appendingPathComponent("Rower.store"))
    }

    private func makeSuite() -> (UserDefaults, String) {
        let name = "LocalWipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    private func fileNumber(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
    }

    /// Runs one statement on the store file with its own SQLite connection; `nil` when it fails
    /// (for example when the table does not exist).
    private nonisolated static func sqliteInt(_ url: URL, _ sql: String) -> Int? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return nil }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        let step = sqlite3_step(statement)
        if step == SQLITE_DONE { return 0 }
        guard step == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int(statement, 0))
    }

    /// Persistent history rows that record a deletion (`ACHANGE.ZCHANGETYPE` 2): exactly what the
    /// CloudKit mirroring would export as record deletions.
    private static let deletionChanges = "SELECT count(*) FROM ACHANGE WHERE ZCHANGETYPE = 2"

    private func interval() -> IntervalWorkout {
        IntervalWorkout(name: "A", repetitions: 2, work: IntervalPhase(length: .time(seconds: 60)),
                        rest: IntervalPhase(length: .time(seconds: 60)))
    }

    @Test func resetThisDeviceReplacesTheStoreFile() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WorkoutStore(url: url)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 3, now: Date()))
        await store.saveInterval(interval())
        let removed = makeSummary(elapsed: 300)
        await store.checkpoint(summary: removed, samplesData: nil, status: .ended)
        await store.delete(id: removed.id)
        // The file keeps persistent history: the delete above is recorded, so the observable below
        // would catch an object wipe.
        #expect((Self.sqliteInt(url, Self.deletionChanges) ?? 0) > 0)
        let before = try fileNumber(url)

        let manager = DeviceManager(ble: BLERower(defaultsSuite: name), strap: FakeHeartRateSensor(),
                                    bluetoothAllowed: true)
        try await SettingsView.deleteAllData(.resetThisDevice, store: store, deviceManager: manager,
                                             defaults: defaults, domain: name)

        #expect(try fileNumber(url) != before)
        #expect((Self.sqliteInt(url, Self.deletionChanges) ?? 0) == 0)
        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(await store.savedIntervals().isEmpty)
        #expect(!store.isTemporary && !store.usesCloudKit)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(".wiped-") }
        #expect(leftovers.isEmpty)

        // The app keeps working on the new file.
        let after = makeSummary(elapsed: 600)
        await store.checkpoint(summary: after, samplesData: nil, status: .ended)
        await store.save(id: after.id)
        #expect(await store.savedSummaries(filter: .all).map(\.id) == [after.id])
        #expect(await WorkoutStore(url: url).savedSummaries(filter: .all).map(\.id) == [after.id])
    }

    @Test func removeStoreFilesTakesTheSidecarsAndSupportFolders() throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = ["Rower.store", "Rower.store-wal", "Rower.store-shm", ".Rower_SUPPORT", "ckAssetFiles", "Other.txt"]
        for item in names {
            try Data([1]).write(to: directory.appendingPathComponent(item))
        }
        let removed = try WorkoutDatabase.removeStoreFiles(at: url)
        #expect(Set(removed) == Set(names.dropLast()))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["Other.txt"])
    }

    @Test func cloudKitMetadataIsDetectedFromTheMirroringTables() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(!WorkoutDatabase.hasCloudKitMetadata(at: url))
        let store = WorkoutStore(url: url)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 1, now: Date()))
        #expect(!WorkoutDatabase.hasCloudKitMetadata(at: url))
        _ = Self.sqliteInt(url, "CREATE TABLE ANSCKRECORDMETADATA (Z_PK INTEGER PRIMARY KEY)")
        #expect(WorkoutDatabase.hasCloudKitMetadata(at: url))
    }

    /// A store that synced before keeps its data when its files cannot be removed: the wipe fails
    /// (the existing alert) instead of deleting objects that would be exported later.
    @Test func failedRemovalAfterCloudKitThrowsAndKeepsTheData() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutStore(url: url)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        store.removeStoreFiles = { url in
            _ = LocalWipeTests.sqliteInt(url, "CREATE TABLE ANSCKRECORDMETADATA (Z_PK INTEGER PRIMARY KEY)")
            throw CocoaError(.fileWriteNoPermission)
        }
        await #expect(throws: CocoaError.self) { try await store.wipeLocally() }
        #expect(await store.savedSummaries(filter: .all).count == 2)
        #expect((Self.sqliteInt(url, Self.deletionChanges) ?? 0) == 0)
        #expect(!store.usesCloudKit && !store.isTemporary)
        let summary = makeSummary(elapsed: 600)
        await store.checkpoint(summary: summary, samplesData: nil, status: .ended)
        await store.save(id: summary.id)
        #expect(await store.savedSummaries(filter: .all).count == 3)
    }

    /// A store that never used CloudKit falls back to deleting the objects.
    @Test func failedRemovalOfALocalStoreDeletesTheObjects() async throws {
        let (directory, url) = try temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorkoutStore(url: url)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        await store.saveInterval(interval())
        store.removeStoreFiles = { _ in throw CocoaError(.fileWriteNoPermission) }
        try await store.wipeLocally()
        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(await store.savedIntervals().isEmpty)
    }

    @Test func inMemoryStoreWipesItsObjects() async throws {
        let store = WorkoutStore(inMemory: true)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        try await store.wipeLocally()
        #expect(await store.savedSummaries(filter: .all).isEmpty)
    }
}
