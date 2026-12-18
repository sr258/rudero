import Foundation
import Testing
@testable import Rower

/// In-memory iCloud key-value store; counts writes so echoes are visible.
private final class FakeCloud: KeyValueCloud {
    var storage: [String: Any] = [:]
    var writes = 0

    func object(forKey key: String) -> Any? { storage[key] }
    func set(_ value: Any?, forKey key: String) {
        writes += 1
        storage[key] = value
    }
    func removeObject(forKey key: String) {
        writes += 1
        storage[key] = nil
    }
    var dictionaryRepresentation: [String: Any] { storage }
    func synchronize() -> Bool { true }
}

/// Settings mirror via the iCloud key-value store (S10 T2; UC-23 AC6).
@MainActor
struct SettingsCloudMirrorTests {
    private func makeDefaults() -> UserDefaults {
        let name = "SettingsCloudMirrorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Lets the main-actor hops of the notification observers run.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    private func postExternal(_ cloud: FakeCloud, reason: Int, keys: [String]) {
        NotificationCenter.default.post(
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
            userInfo: [NSUbiquitousKeyValueStoreChangeReasonKey: reason,
                       NSUbiquitousKeyValueStoreChangedKeysKey: keys])
    }

    // MARK: - Allowlist

    @Test func allowlistIsExactlyTheSyncedSettings() {
        #expect(SyncedSettings.keys == [
            "profile.birthYear", "profile.weightKg", "profile.weightUnit", "profile.sex",
            "profile.maxHR", "profile.restingHR", "calories.source", "session.autoPause",
            "session.strokeRateSource", "announce.phaseSound", "announce.voice",
            "weeklyGoal.history", "weeklyGoal.showOnHome", "session.recentTargets", "tips.noteShown",
        ])
        #expect(SyncedSettings.tipNoteShownKey == "tips.noteShown")
    }

    @Test func allowlistContainsNoPerDeviceKey() {
        let perDevice: Set<String> = [
            CloudSyncKeys.syncEnabled, CloudSyncKeys.consentDate, CloudSyncKeys.appliedResetDate,
            SyncedSettings.resetDateKey, RecoveryRules.ownIDsKey,
            "session.lastLevel", "ghost.fixedPace", "statistics.period", "statistics.metric",
            "program.minutes", "program.peak", "history.chartAxis", "history.filter",
            "live.hero", "live.compactSecondary",
        ]
        #expect(SyncedSettings.keys.isDisjoint(with: perDevice))
    }

    @Test func allowlistKeysAreKnownSettingsKeys() {
        // Typo guard: every synced key is a backed-up settings key, except the tip flag.
        let known = Set(Backup.keys.keys).union([SyncedSettings.tipNoteShownKey])
        #expect(SyncedSettings.keys.isSubset(of: known))
    }

    // MARK: - Merge

    @Test func mergeCloudWinsUploadsLocalOnlyAndIgnoresOtherKeys() {
        let result = SyncedSettings.mergeOnEnable(
            local: ["profile.sex": "male", "profile.maxHR": 180, "session.lastLevel": 7],
            cloud: ["profile.sex": "female", "announce.voice": true, "live.hero": "pace"])
        #expect(result.toLocal.count == 2)
        #expect(result.toLocal["profile.sex"] as? String == "female")
        #expect(result.toLocal["announce.voice"] as? Bool == true)
        #expect(result.toCloud.count == 1)
        #expect(result.toCloud["profile.maxHR"] as? Int == 180)
    }

    @Test func startMergesBothWays() {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        defaults.set("male", forKey: "profile.sex")
        defaults.set(180, forKey: "profile.maxHR")
        defaults.set(7, forKey: "session.lastLevel")
        cloud.storage = ["profile.sex": "female", "announce.voice": true]
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        #expect(defaults.string(forKey: "profile.sex") == "female")
        #expect(defaults.object(forKey: "announce.voice") as? Bool == true)
        #expect(cloud.storage["profile.maxHR"] as? Int == 180)
        #expect(cloud.storage["session.lastLevel"] == nil)
    }

    // MARK: - Local → cloud

    @Test func localChangeAndRemovalArePushed() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }

        defaults.set(72.5, forKey: "profile.weightKg")
        defaults.set(3, forKey: "session.lastLevel")
        await settle()
        #expect(cloud.storage["profile.weightKg"] as? Double == 72.5)
        #expect(cloud.storage["session.lastLevel"] == nil)

        defaults.removeObject(forKey: "profile.weightKg")
        await settle()
        #expect(cloud.storage["profile.weightKg"] == nil)
    }

    // MARK: - Cloud → local

    @Test func externalChangeIsAppliedAndNotEchoed() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        await settle()

        cloud.storage["profile.sex"] = "female"
        cloud.storage["live.hero"] = "pace"
        let writes = cloud.writes
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreServerChange, keys: ["profile.sex", "live.hero"])
        await settle()
        #expect(defaults.string(forKey: "profile.sex") == "female")
        #expect(defaults.object(forKey: "live.hero") == nil)
        #expect(cloud.writes == writes)
    }

    @Test func externalRemovalIsApplied() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        cloud.storage["announce.phaseSound"] = false
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        #expect(defaults.object(forKey: "announce.phaseSound") as? Bool == false)

        cloud.storage["announce.phaseSound"] = nil
        let writes = cloud.writes
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreServerChange, keys: ["announce.phaseSound"])
        await settle()
        #expect(defaults.object(forKey: "announce.phaseSound") == nil)
        #expect(cloud.writes == writes)
    }

    @Test func initialSyncAfterEmptyStartMakesCloudWinAndReuploads() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        defaults.set("male", forKey: "profile.sex")
        defaults.set(1980, forKey: "profile.birthYear")
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        // The empty store took the local values first.
        #expect(cloud.storage["profile.sex"] as? String == "male")

        // The first download replaces the store's contents.
        cloud.storage = ["profile.sex": "female", "profile.maxHR": 185]
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreInitialSyncChange,
                     keys: ["profile.sex", "profile.maxHR"])
        await settle()
        #expect(defaults.string(forKey: "profile.sex") == "female")
        #expect(defaults.integer(forKey: "profile.maxHR") == 185)
        #expect(cloud.storage["profile.birthYear"] as? Int == 1980)
        #expect(cloud.storage["profile.sex"] as? String == "female")
    }

    @Test func accountChangeMergesCloudWinsAndUploadsLocalOnly() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        defaults.set("male", forKey: "profile.sex")
        defaults.set(1980, forKey: "profile.birthYear")
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }

        // Another Apple ID: the store now holds that account's values.
        cloud.storage = ["profile.sex": "female", "live.hero": "pace"]
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreAccountChange, keys: ["profile.sex"])
        await settle()
        #expect(defaults.string(forKey: "profile.sex") == "female")
        #expect(defaults.object(forKey: "live.hero") == nil)
        #expect(cloud.storage["profile.birthYear"] as? Int == 1980)
    }

    @Test func quotaViolationChangesNothing() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        defaults.set("male", forKey: "profile.sex")
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }

        cloud.storage["profile.sex"] = "female"
        let writes = cloud.writes
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreQuotaViolationChange, keys: ["profile.sex"])
        await settle()
        #expect(defaults.string(forKey: "profile.sex") == "male")
        #expect(cloud.writes == writes)
    }

    // MARK: - Stop

    @Test func stopKeepsValuesAndEndsMirroring() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        defaults.set(true, forKey: "session.autoPause")
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        mirror.stop()
        #expect(!mirror.isRunning)
        #expect(defaults.object(forKey: "session.autoPause") as? Bool == true)
        #expect(cloud.storage["session.autoPause"] as? Bool == true)

        defaults.set(false, forKey: "session.autoPause")
        cloud.storage["profile.sex"] = "female"
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreServerChange, keys: ["profile.sex"])
        await settle()
        #expect(cloud.storage["session.autoPause"] as? Bool == true)
        #expect(defaults.object(forKey: "profile.sex") == nil)
    }

    // MARK: - Delete Data on All Devices (S10 F3)

    /// One value of the right type for every allowlisted key.
    private static let sample: [String: Any] = [
        "profile.birthYear": 1980, "profile.weightKg": 80.0, "profile.weightUnit": "kg", "profile.sex": "male",
        "profile.maxHR": 185, "profile.restingHR": 55, "calories.source": "console", "session.autoPause": false,
        "session.strokeRateSource": "consoleSmoothed", "announce.phaseSound": false, "announce.voice": false,
        "weeklyGoal.history": Data([1, 2, 3]), "weeklyGoal.showOnHome": false,
        "session.recentTargets": Data([4, 5]), "tips.noteShown": true,
    ]

    @Test func sampleCoversTheAllowlist() {
        #expect(Set(Self.sample.keys) == SyncedSettings.keys)
    }

    /// The owner's I-test: the removals of every synced key reach a running mirror, not only the goal.
    @Test func externalRemovalOfEveryKeyIsApplied() async {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        cloud.storage = Self.sample
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        for key in SyncedSettings.keys { #expect(defaults.object(forKey: key) != nil, "\(key)") }

        let other = makeDefaults()
        SettingsCloudMirror.deleteSettingsOnAllDevices(cloud: cloud, defaults: other, now: Date())
        let writes = cloud.writes
        postExternal(cloud, reason: NSUbiquitousKeyValueStoreServerChange,
                     keys: Array(CloudSyncRules.cloudSettingsKeysToDelete) + [SyncedSettings.resetDateKey])
        await settle()
        for key in CloudSyncRules.cloudSettingsKeysToDelete {
            #expect(defaults.object(forKey: key) == nil, "\(key)")
        }
        #expect(defaults.bool(forKey: SyncedSettings.tipNoteShownKey))
        #expect(cloud.writes == writes)
    }

    @Test func deleteSettingsOnAllDevicesKeepsTheTipFlagAndSetsTheMarker() {
        let defaults = makeDefaults()
        let cloud = FakeCloud()
        cloud.storage = Self.sample
        cloud.storage["live.hero"] = "pace"
        let now = Date(timeIntervalSince1970: 5_000)
        SettingsCloudMirror.deleteSettingsOnAllDevices(cloud: cloud, defaults: defaults, now: now)
        #expect(Set(cloud.storage.keys) == ["tips.noteShown", SyncedSettings.resetDateKey, "live.hero"])
        #expect(cloud.storage[SyncedSettings.resetDateKey] as? Date == now)
        #expect(defaults.object(forKey: CloudSyncKeys.appliedResetDate) as? Date == now)
    }

    /// The bug behind the owner's partial removal: a device that did not observe the removals (app
    /// not running, notification before `start()`) merged its values as "local only" and uploaded
    /// them again. With the marker it drops them instead.
    @Test func startAfterMissedResetDropsStaleValuesInsteadOfUploading() {
        let defaults = makeDefaults()
        defaults.set(Date(timeIntervalSince1970: 1_000), forKey: CloudSyncKeys.consentDate)
        for (key, value) in Self.sample { defaults.set(value, forKey: key) }
        let cloud = FakeCloud()
        cloud.storage = ["tips.noteShown": true, SyncedSettings.resetDateKey: Date(timeIntervalSince1970: 2_000)]
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        for key in CloudSyncRules.cloudSettingsKeysToDelete {
            #expect(defaults.object(forKey: key) == nil, "\(key)")
            #expect(cloud.storage[key] == nil, "\(key)")
        }
        #expect(defaults.bool(forKey: SyncedSettings.tipNoteShownKey))
        #expect(defaults.object(forKey: CloudSyncKeys.appliedResetDate) as? Date == Date(timeIntervalSince1970: 2_000))
    }

    @Test func turningOnAfterAResetStillUploadsLocalValues() {
        let defaults = makeDefaults()
        defaults.set(Date(timeIntervalSince1970: 3_000), forKey: CloudSyncKeys.consentDate)
        defaults.set(1980, forKey: "profile.birthYear")
        let cloud = FakeCloud()
        cloud.storage = [SyncedSettings.resetDateKey: Date(timeIntervalSince1970: 2_000)]
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        #expect(defaults.integer(forKey: "profile.birthYear") == 1980)
        #expect(cloud.storage["profile.birthYear"] as? Int == 1980)
    }

    @Test func appliedResetIsNotAppliedTwice() {
        let defaults = makeDefaults()
        defaults.set(Date(timeIntervalSince1970: 1_000), forKey: CloudSyncKeys.consentDate)
        defaults.set(Date(timeIntervalSince1970: 2_000), forKey: CloudSyncKeys.appliedResetDate)
        defaults.set(1980, forKey: "profile.birthYear")
        let cloud = FakeCloud()
        cloud.storage = [SyncedSettings.resetDateKey: Date(timeIntervalSince1970: 2_000)]
        let mirror = SettingsCloudMirror(defaults: defaults, cloud: cloud)
        mirror.start()
        defer { mirror.stop() }
        #expect(cloud.storage["profile.birthYear"] as? Int == 1980)
    }

    @Test func keysToDropAfterResetRule() {
        let local: [String: Any] = ["profile.sex": "male", "profile.maxHR": 180, "tips.noteShown": true, "live.hero": "pace"]
        let cloud: [String: Any] = ["profile.maxHR": 190]
        let reset = Date(timeIntervalSince1970: 2_000)
        let early = Date(timeIntervalSince1970: 1_000), late = Date(timeIntervalSince1970: 3_000)
        #expect(SyncedSettings.keysToDropAfterReset(local: local, cloud: cloud, resetDate: reset,
                                                    consentDate: early, appliedReset: nil) == ["profile.sex"])
        #expect(SyncedSettings.keysToDropAfterReset(local: local, cloud: cloud, resetDate: reset,
                                                    consentDate: nil, appliedReset: early) == ["profile.sex"])
        #expect(SyncedSettings.keysToDropAfterReset(local: local, cloud: cloud, resetDate: nil,
                                                    consentDate: early, appliedReset: nil).isEmpty)
        #expect(SyncedSettings.keysToDropAfterReset(local: local, cloud: cloud, resetDate: reset,
                                                    consentDate: late, appliedReset: nil).isEmpty)
        #expect(SyncedSettings.keysToDropAfterReset(local: local, cloud: cloud, resetDate: reset,
                                                    consentDate: early, appliedReset: reset).isEmpty)
    }
}
