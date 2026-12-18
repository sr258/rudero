import Foundation
import RowerKit
import SwiftUI
import Testing
@testable import Rower

/// Settings and onboarding rules extracted from the views (S06a Decisions 10, 12, 13).
/// Every test uses its own defaults suite, never `.standard`.
@MainActor
struct SettingsRulesTests {
    private func makeSuite() -> (UserDefaults, String) {
        let name = "SettingsRulesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (defaults, name)
    }

    private func makeManager(suite: String, strap: FakeHeartRateSensor) -> DeviceManager {
        DeviceManager(ble: BLERower(defaultsSuite: suite), strap: strap, bluetoothAllowed: true)
    }

    @Test func strokeRateSourceLabels() {
        #expect(MetricsSettingsSections.label(.strokeCount) == LocalizedStringKey("From stroke count"))
        #expect(MetricsSettingsSections.label(.consoleSmoothed) == LocalizedStringKey("Console, smoothed"))
        #expect(StrokeRateSource.allCases.count == 2)
    }

    @Test func zoneRangeText() {
        #expect(ProfileSettingsRules.zoneRange(89...106) == "89–106 bpm")
        #expect(HeartRateZoneStyle.title(2, range: 89...106) == "Zone 2 · Light · 89–106 bpm")
    }

    @Test func calorieOptionEnabledOnlyWithCompleteProfile() {
        let year = Fixtures.profileYear
        #expect(CalorieSettingRules.canSelect(.estimate, profile: Fixtures.profile, year: year))
        #expect(!CalorieSettingRules.canSelect(.estimate, profile: Profile(birthYear: 1980), year: year))
        #expect(CalorieSettingRules.canSelect(.console, profile: Profile(), year: year))
    }

    @Test func deleteAllWipesWorkoutsPlansFlagsAndDevices() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: ProfileKeys.onboardingCompleted)
        defaults.set(1990, forKey: ProfileKeys.birthYear)
        defaults.set("some-id", forKey: "rememberedRowerID")
        defaults.set("Rower", forKey: "rememberedRowerName")
        defaults.set(false, forKey: HomeModel.showDemoKey)
        let strap = FakeHeartRateSensor()
        await strap.select(DiscoveredStrap(id: UUID(), name: "Strap", signal: nil))
        let manager = makeManager(suite: name, strap: strap)
        await manager.settled()
        #expect(manager.rememberedRowerName == "Rower")
        #expect(manager.strap.rememberedName == "Strap")
        let store = WorkoutStore(inMemory: true)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 3, now: Date()))
        await store.saveInterval(IntervalWorkout(name: "Plan", repetitions: 3,
                                                 work: IntervalPhase(length: .time(seconds: 10)),
                                                 rest: IntervalPhase(length: .time(seconds: 10))))
        #expect(await store.savedSummaries(filter: .all).count == 3)
        #expect(await store.savedIntervals().count == 1)

        try await SettingsView.deleteAllData(store: store, deviceManager: manager, defaults: defaults, domain: name)
        await manager.settled()

        #expect(await store.savedSummaries(filter: .all).isEmpty)
        #expect(await store.savedIntervals().isEmpty)
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted) == false)
        #expect(defaults.object(forKey: ProfileKeys.birthYear) == nil)
        #expect(manager.rememberedRowerName == nil)
        #expect(manager.strap.rememberedName == nil)
        #expect(await strap.forgetCount == 1)
        #expect(!manager.bluetoothAllowed)
        #expect(defaults.object(forKey: HomeModel.showDemoKey) == nil)
    }

    @Test func deleteIsDisabledOnlyDuringASession() {
        #expect(SettingsView.canDeleteAllData(sessionActive: false))
        #expect(!SettingsView.canDeleteAllData(sessionActive: true))
    }

    @Test func voiceFooterNamesWhereVoicesAreDownloaded() {
        #if os(iOS)
        #expect(SoundsSettingsSections.announcementsFooter.contains("Spoken Content → Voices"))
        #else
        #expect(SoundsSettingsSections.announcementsFooter.contains("Manage Voices"))
        #endif
    }

    @Test func zonesHintShowsExactlyWithoutZones() {
        #expect(HeartRateZonesSettingsSection.showsHint(zones: nil))
        #expect(!HeartRateZonesSettingsSection.showsHint(zones: HeartRateZones(maxHR: 190)))
        #expect(Profile().zones(in: 2026) == nil)
        #expect(Profile(birthYear: 2006).zones(in: 2026) != nil)
    }

    @Test func completingOnboardingSetsTheFlagAndAllowsBluetooth() {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let manager = DeviceManager(ble: BLERower(defaultsSuite: name), strap: FakeHeartRateSensor(),
                                    bluetoothAllowed: false)
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted) == false)
        RootView.completeOnboarding(defaults: defaults, deviceManager: manager)
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted))
        #expect(manager.bluetoothAllowed)
    }

    /// "Later" on the Bluetooth step: completing onboarding does not start Bluetooth, a relaunch does
    /// not either, and "Allow Bluetooth" on Home does (UC-21 AC3).
    @Test func laterDefersBluetoothUntilAllowOnHome() {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        let manager = DeviceManager(ble: BLERower(defaultsSuite: name), strap: FakeHeartRateSensor(),
                                    bluetoothAllowed: false)
        defaults.set(true, forKey: ProfileKeys.bluetoothDeferred)
        RootView.completeOnboarding(defaults: defaults, deviceManager: manager)
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted))
        #expect(!manager.bluetoothAllowed)
        #expect(!OnboardingRules.startsBluetooth(defaults: defaults))
        #expect(HomeModel.showsBluetoothDeferred(bluetoothAllowed: manager.bluetoothAllowed, isDemo: false))

        RootView.allowBluetooth(defaults: defaults, deviceManager: manager)
        #expect(manager.bluetoothAllowed)
        #expect(defaults.object(forKey: ProfileKeys.bluetoothDeferred) == nil)
        #expect(OnboardingRules.startsBluetooth(defaults: defaults))
        #expect(!HomeModel.showsBluetoothDeferred(bluetoothAllowed: manager.bluetoothAllowed, isDemo: false))
    }

    @Test func failedWipeLeavesDefaultsAndDevicesUntouched() async {
        struct WipeFailure: Error {}
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: ProfileKeys.onboardingCompleted)
        defaults.set(1990, forKey: ProfileKeys.birthYear)
        defaults.set("some-id", forKey: "rememberedRowerID")
        defaults.set("Rower", forKey: "rememberedRowerName")
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        await manager.settled()
        await #expect(throws: WipeFailure.self) {
            try await SettingsView.deleteAllData(store: WorkoutStore(inMemory: true), deviceManager: manager,
                                                 defaults: defaults, domain: name,
                                                 wipeStore: { throw WipeFailure() })
        }
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted))
        #expect(defaults.integer(forKey: ProfileKeys.birthYear) == 1990)
        await manager.settled()
        #expect(manager.rememberedRowerName == "Rower")
        #expect(manager.bluetoothAllowed)
    }

    @Test func deleteAllDataClearsTheDeferredChoice() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: ProfileKeys.onboardingCompleted)
        defaults.set(true, forKey: ProfileKeys.bluetoothDeferred)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        try await SettingsView.deleteAllData(store: WorkoutStore(inMemory: true), deviceManager: manager,
                                             defaults: defaults, domain: name)
        #expect(defaults.object(forKey: ProfileKeys.bluetoothDeferred) == nil)
    }

    // MARK: - Apple Health (S06c T3)

    @Test func showsExplanationOnlyWhenTurningOnWithoutPermission() {
        #expect(HealthSettingRules.showsExplanation(turningOn: true, needsExplanation: true))
        #expect(!HealthSettingRules.showsExplanation(turningOn: true, needsExplanation: false))
        #expect(!HealthSettingRules.showsExplanation(turningOn: false, needsExplanation: true))
    }

    @Test func offersBackfillOnceWhenAuthorizedWithSavedWorkouts() {
        #expect(HealthSettingRules.offersBackfill(authorization: .authorized, alreadyOffered: false, savedCount: 3))
        #expect(!HealthSettingRules.offersBackfill(authorization: .authorized, alreadyOffered: true, savedCount: 3))
        #expect(!HealthSettingRules.offersBackfill(authorization: .authorized, alreadyOffered: false, savedCount: 0))
        #expect(!HealthSettingRules.offersBackfill(authorization: .denied, alreadyOffered: false, savedCount: 3))
        #expect(!HealthSettingRules.offersBackfill(authorization: .notDetermined, alreadyOffered: false, savedCount: 3))
    }

    @Test func healthSectionAndFooterVisibilityFollowTheState() {
        #expect(!HealthSettingRules.showsSection(.unavailable))
        for state in [HealthSettingState.off, .on, .denied] {
            #expect(HealthSettingRules.showsSection(state))
        }
        #expect(HealthSettingRules.showsDeniedFooter(.denied))
        for state in [HealthSettingState.off, .on, .unavailable] {
            #expect(!HealthSettingRules.showsDeniedFooter(state))
        }
        #expect(HealthSettingRules.isOn(.on) && HealthSettingRules.isOn(.denied))
        #expect(!HealthSettingRules.isOn(.off))
    }

    @Test func deleteMessagesNameScopeAndHealthOnlyWhereAvailable() {
        let note = "Workouts saved to Apple Health stay there; delete them in the Health app."
        let local = DataDeletionRules.message(.deleteAll, healthAvailable: false, isMac: false)
        #expect(local == "All workouts, your profile and all settings on this device are deleted. The rower and heart rate strap are forgotten. Data in iCloud stays; you can delete it in the Settings app under Apple Account → iCloud.")
        #expect(DataDeletionRules.message(.deleteAll, healthAvailable: false, isMac: true)
                .hasSuffix("Data in iCloud stays; you can delete it in System Settings under Apple Account → iCloud."))
        #expect(DataDeletionRules.message(.deleteAll, healthAvailable: true, isMac: false) == local + " " + note)
        let all = DataDeletionRules.message(.allDevices, healthAvailable: false, isMac: false)
        #expect(all.hasPrefix("Workouts, intervals, programs, your profile and settings are deleted on this device and on all devices that sync with this iCloud account. This cannot be undone."))
        #expect(all.contains("offline"))
        let reset = DataDeletionRules.message(.resetThisDevice, healthAvailable: true, isMac: false)
        #expect(reset.contains("sync is turned off") && reset.contains("Your data in iCloud and on your other devices stays."))
        #expect(reset.hasSuffix(note))
        for deletion in [DataDeletion.allDevices, .resetThisDevice, .deleteAll] {
            #expect(!DataDeletionRules.message(deletion, healthAvailable: false, isMac: false).contains("Apple Health"))
        }
    }

    @Test func deleteChoicesFollowSyncAndAccount() {
        #expect(DataDeletionRules.choices(account: .available, isOn: true) == [.allDevices, .resetThisDevice])
        #expect(DataDeletionRules.choices(account: .available, isOn: false) == [.deleteAll])
        // The store runs locally despite the consent: a delete would not reach the other devices.
        #expect(DataDeletionRules.choices(account: .available, isOn: true, launchError: true) == [.deleteAll])
        for account in [CloudAccount.noAccount, .unknown, .unsupportedBuild] {
            #expect(DataDeletionRules.choices(account: account, isOn: true) == [.deleteAll])
            #expect(DataDeletionRules.choices(account: account, isOn: false) == [.deleteAll])
        }
        #expect(DataDeletionRules.footer([.deleteAll]) == nil)
        #expect(DataDeletionRules.footer([.allDevices, .resetThisDevice]) != nil)
    }

    @Test func deleteLabelsAndIdentifiers() {
        #expect(DataDeletionRules.rowTitle(.allDevices) == LocalizedStringKey("Delete Data on All Devices…"))
        #expect(DataDeletionRules.rowTitle(.resetThisDevice) == LocalizedStringKey("Reset This Device…"))
        #expect(DataDeletionRules.rowTitle(.deleteAll) == LocalizedStringKey("Delete All Data…"))
        #expect(DataDeletionRules.alertTitle(.allDevices) == LocalizedStringKey("Delete Data on All Devices?"))
        #expect(DataDeletionRules.alertTitle(.resetThisDevice) == LocalizedStringKey("Reset This Device?"))
        #expect(DataDeletionRules.alertTitle(.deleteAll) == LocalizedStringKey("Delete All Data?"))
        #expect(DataDeletionRules.confirmTitle(.resetThisDevice) == LocalizedStringKey("Reset"))
        #expect(DataDeletionRules.confirmTitle(.allDevices) == LocalizedStringKey("Delete"))
        #expect(DataDeletionRules.identifier(.deleteAll) == "settings.deleteAll")
        #expect(DataDeletionRules.identifier(.allDevices) == "settings.deleteAllDevices")
        #expect(DataDeletionRules.identifier(.resetThisDevice) == "settings.resetDevice")
        #expect(DataDeletion.deleteAll.isLocal && DataDeletion.resetThisDevice.isLocal && !DataDeletion.allDevices.isLocal)
    }

    /// M1/L5: disabled during a session, while sync switches and while a wipe runs.
    @Test func deleteEnabledRule() {
        #expect(DataDeletionRules.isEnabled(sessionActive: false, iCloudBusy: false, deleting: false))
        #expect(!DataDeletionRules.isEnabled(sessionActive: true, iCloudBusy: false, deleting: false))
        #expect(!DataDeletionRules.isEnabled(sessionActive: false, iCloudBusy: true, deleting: false))
        #expect(!DataDeletionRules.isEnabled(sessionActive: false, iCloudBusy: false, deleting: true))
    }

    @Test func keptKeysKeepTheTipFlagAndOnlyAllDevicesKeepsTheConsent() {
        #expect(DataDeletionRules.keptKeys(.deleteAll) == [SyncedSettings.tipNoteShownKey])
        #expect(DataDeletionRules.keptKeys(.resetThisDevice) == [SyncedSettings.tipNoteShownKey])
        #expect(DataDeletionRules.keptKeys(.allDevices) == [
            SyncedSettings.tipNoteShownKey, CloudSyncKeys.syncEnabled, CloudSyncKeys.consentDate,
            CloudSyncKeys.appliedResetDate,
        ])
    }

    @Test func deleteKeysAreInTheCatalogAndOldOnesGone() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Rower/Resources/Localizable.xcstrings")
        let catalog = try String(contentsOf: url, encoding: .utf8)
        let keys = ["Delete Data on All Devices…", "Reset This Device…", "Delete All Data…",
                    "Delete Data on All Devices?", "Reset This Device?", "Delete All Data?", "Reset", "Delete", "Data","Workouts, intervals, programs, your profile and settings are deleted on this device and on all devices that sync with this iCloud account. This cannot be undone.",
                 "Devices that are offline follow as soon as they are online. The rower and heart rate strap are forgotten on this device.",
                 "All workouts, your profile and all settings on this device are deleted and sync is turned off. The rower and heart rate strap are forgotten.",
                 "Your data in iCloud and on your other devices stays.",
                 "All workouts, your profile and all settings on this device are deleted. The rower and heart rate strap are forgotten.",
                 "Data in iCloud stays; you can delete it in System Settings under Apple Account → iCloud.",
                 "Data in iCloud stays; you can delete it in the Settings app under Apple Account → iCloud.",
                 "Workouts saved to Apple Health stay there; delete them in the Health app.",
                 "Delete Data on All Devices also deletes it on your other devices that sync with this iCloud account. Reset This Device deletes only the data here and turns off sync."]
        for key in keys { #expect(catalog.contains("\"\(key)\" : {"), "missing \(key)") }
        for old in ["Copies in iCloud are deleted too, also on your other devices with sync on.", "iCloud Copies Not Deleted",
                    "Delete all data?", "Delete all data…"] {
            #expect(!catalog.contains("\"\(old)\" : {"), "obsolete \(old)")
        }
    }

    @Test func sexLabelsAreNotSpecifiedFemaleMale() {
        #expect(ProfileSexRow.label(.notSpecified) == LocalizedStringKey("Not specified"))
        #expect(ProfileSexRow.label(.female) == LocalizedStringKey("Female"))
        #expect(ProfileSexRow.label(.male) == LocalizedStringKey("Male"))
    }

    // MARK: - Delete with iCloud (S10 F3)

    private final class Calls { var list: [String] = [] }

    private func makeCloud(store: WorkoutStore, defaults: UserDefaults, calls: Calls) -> CloudSync {
        let cloud = CloudSync(store: store, defaults: defaults, cloudKitEnabled: false)
        cloud.cloudKitEnabled = true
        cloud.account = .available
        cloud.mirrorStop = { calls.list.append("stopMirror") }
        cloud.mirrorStart = { calls.list.append("startMirror") }
        cloud.deleteCloudSettings = { calls.list.append("removeKVS") }
        return cloud
    }

    private func seedSyncedDevice(_ defaults: UserDefaults) {
        defaults.set(true, forKey: CloudSyncKeys.syncEnabled)
        defaults.set(Date(timeIntervalSince1970: 1_000), forKey: CloudSyncKeys.consentDate)
        defaults.set(true, forKey: SyncedSettings.tipNoteShownKey)
        defaults.set(1990, forKey: ProfileKeys.birthYear)
        defaults.set(true, forKey: ProfileKeys.onboardingCompleted)
    }

    @Test func deleteOnAllDevicesKeepsSyncOnAndRemovesCloudSettings() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        seedSyncedDevice(defaults)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        let store = WorkoutStore(inMemory: true)
        let calls = Calls()
        let cloud = makeCloud(store: store, defaults: defaults, calls: calls)
        #expect(cloud.isOn)

        try await SettingsView.deleteAllData(
            .allDevices, store: store, deviceManager: manager, defaults: defaults, domain: name, cloud: cloud,
            wipeStore: { calls.list.append("wipeStore") })

        // No store reopen and no zone delete: the store deletes while it syncs.
        #expect(calls.list == ["stopMirror", "removeKVS", "wipeStore", "startMirror"])
        #expect(defaults.object(forKey: ProfileKeys.birthYear) == nil)
        #expect(defaults.bool(forKey: ProfileKeys.onboardingCompleted) == false)
        #expect(defaults.bool(forKey: CloudSyncKeys.syncEnabled))
        #expect(defaults.object(forKey: CloudSyncKeys.consentDate) as? Date == Date(timeIntervalSince1970: 1_000))
        #expect(cloud.isOn)
        #expect(defaults.bool(forKey: SyncedSettings.tipNoteShownKey))
        #expect(RecoveryRules.storedOwnIDs(defaults) == [])
    }

    /// The store deletes the objects through its context while it still uses CloudKit, so the
    /// mirroring exports the deletions (the in-memory store stands in; it never syncs in tests).
    @Test func deleteOnAllDevicesDeletesStoreObjects() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        seedSyncedDevice(defaults)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        let store = WorkoutStore(inMemory: true)
        await store.insert(bulk: DemoWorkoutGenerator.bulk(count: 2, now: Date()))
        let cloud = makeCloud(store: store, defaults: defaults, calls: Calls())
        try await SettingsView.deleteAllData(.allDevices, store: store, deviceManager: manager, defaults: defaults,
                                             domain: name, cloud: cloud)
        #expect(await store.savedSummaries(filter: .all).isEmpty)
    }

    @Test func deleteOnAllDevicesRestartsTheMirrorWhenTheWipeFails() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        seedSyncedDevice(defaults)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        let store = WorkoutStore(inMemory: true)
        let calls = Calls()
        let cloud = makeCloud(store: store, defaults: defaults, calls: calls)
        await #expect(throws: CocoaError.self) {
            try await SettingsView.deleteAllData(
                .allDevices, store: store, deviceManager: manager, defaults: defaults, domain: name, cloud: cloud,
                wipeStore: { throw CocoaError(.fileWriteUnknown) })
        }
        #expect(calls.list == ["stopMirror", "removeKVS", "startMirror"])
        #expect(cloud.isOn && defaults.object(forKey: ProfileKeys.birthYear) as? Int == 1990)
    }

    @Test func resetThisDeviceIsLocalAndTurnsSyncOff() async throws {
        for kind in [DataDeletion.resetThisDevice, .deleteAll] {
            let (defaults, name) = makeSuite()
            defer { defaults.removePersistentDomain(forName: name) }
            seedSyncedDevice(defaults)
            defaults.set(Date(), forKey: CloudSyncKeys.appliedResetDate)
            let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
            let store = WorkoutStore(inMemory: true)
            let calls = Calls()
            let cloud = makeCloud(store: store, defaults: defaults, calls: calls)

            try await SettingsView.deleteAllData(
                kind, store: store, deviceManager: manager, defaults: defaults, domain: name, cloud: cloud,
                wipeStore: { calls.list.append("wipeStore") })

            // Never the key-value removal; the mirror stays stopped.
            #expect(calls.list == ["stopMirror", "wipeStore"])
            #expect(defaults.object(forKey: ProfileKeys.birthYear) == nil)
            #expect(defaults.object(forKey: CloudSyncKeys.syncEnabled) == nil)
            #expect(defaults.object(forKey: CloudSyncKeys.consentDate) == nil)
            #expect(defaults.object(forKey: CloudSyncKeys.appliedResetDate) == nil)
            #expect(!cloud.isOn && cloud.consentDate == nil)
            #expect(defaults.bool(forKey: SyncedSettings.tipNoteShownKey))
        }
    }

    @Test func deleteAllWithoutTipFlagDoesNotCreateIt() async throws {
        for kind in [DataDeletion.allDevices, .resetThisDevice, .deleteAll] {
            let (defaults, name) = makeSuite()
            defer { defaults.removePersistentDomain(forName: name) }
            let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
            let store = WorkoutStore(inMemory: true)
            try await SettingsView.deleteAllData(kind, store: store, deviceManager: manager, defaults: defaults,
                                                 domain: name, cloud: makeCloud(store: store, defaults: defaults, calls: Calls()))
            #expect(defaults.object(forKey: SyncedSettings.tipNoteShownKey) == nil)
        }
    }

    @Test func cloudKeyRemovalKeepsTheTipFlagOnly() {
        let keys = CloudSyncRules.cloudSettingsKeysToDelete
        #expect(!keys.contains(SyncedSettings.tipNoteShownKey))
        #expect(keys.union([SyncedSettings.tipNoteShownKey]) == SyncedSettings.keys)
    }

    /// S10 review L3: a failed local wipe after the cloud step leaves sync off, not "on" but inactive.
    @Test func failedLocalWipeLeavesSyncOff() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: CloudSyncKeys.syncEnabled)
        defaults.set(Date(), forKey: CloudSyncKeys.consentDate)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        let store = WorkoutStore(inMemory: true)
        let cloud = makeCloud(store: store, defaults: defaults, calls: Calls())
        await #expect(throws: CocoaError.self) {
            try await SettingsView.deleteAllData(
                store: store, deviceManager: manager, defaults: defaults, domain: name, cloud: cloud,
                wipeStore: { throw CocoaError(.fileWriteUnknown) })
        }
        #expect(!cloud.isOn && cloud.consentDate == nil)
        #expect(defaults.object(forKey: CloudSyncKeys.syncEnabled) == nil)
    }

    /// S10 review M2: the own unsaved set survives the wipe as an empty list, so the next launch does
    /// not adopt unsaved workouts synced from other devices.
    @Test func deleteAllKeepsAnEmptyOwnUnsavedSet() async throws {
        let (defaults, name) = makeSuite()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set([UUID().uuidString], forKey: RecoveryRules.ownIDsKey)
        let manager = makeManager(suite: name, strap: FakeHeartRateSensor())
        try await SettingsView.deleteAllData(store: WorkoutStore(inMemory: true), deviceManager: manager,
                                             defaults: defaults, domain: name)
        #expect(RecoveryRules.storedOwnIDs(defaults) == [])
    }
}

/// Weekly goal rules of Home and Settings (S09 Decisions 10-14, UC-20).
@MainActor
struct WeeklyGoalRulesTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Wednesday 2026-11-25 12:00 UTC.
    private var now: Date { Date(timeIntervalSince1970: 1_795_608_000) }

    private func workout(km: Int, daysAgo: Int = 0) -> WorkoutSummary {
        var summary = DemoWorkoutGenerator.examples(now: now)[0].summary
        summary.id = UUID()
        summary.startDate = now.addingTimeInterval(-Double(daysAgo) * 86_400)
        summary.distanceMeters = km * 1000
        return summary
    }

    private func history(_ goal: WeeklyGoal?) -> WeeklyGoalHistory {
        var history = WeeklyGoalHistory()
        history.set(goal, now: now, calendar: calendar)
        return history
    }

    @Test func hiddenWinsOverEverything() {
        let state = WeeklyGoalHome.state(history: history(.distance(km: 20)), showOnHome: false,
                                         summaries: [], now: now, calendar: calendar)
        #expect(state == .hidden)
    }

    @Test func withoutGoalHomeShowsTheButton() {
        #expect(WeeklyGoalHome.state(history: WeeklyGoalHistory(), showOnHome: true, summaries: [],
                                     now: now, calendar: calendar) == .setButton)
        #expect(WeeklyGoalHome.state(history: history(nil), showOnHome: true, summaries: [],
                                     now: now, calendar: calendar) == .setButton)
    }

    /// NFR-24, S09c Decision 14: until the store is open a set goal shows a progress view, not a
    /// ring computed from no workouts; hidden and "Set weekly goal" need no store data.
    @Test func goalWaitsForTheStore() {
        #expect(WeeklyGoalHome.state(history: history(.distance(km: 20)), showOnHome: true, summaries: [],
                                     summariesLoaded: false, now: now, calendar: calendar) == .loading)
        #expect(WeeklyGoalHome.state(history: history(nil), showOnHome: true, summaries: [],
                                     summariesLoaded: false, now: now, calendar: calendar) == .setButton)
        #expect(WeeklyGoalHome.state(history: history(.distance(km: 20)), showOnHome: false, summaries: [],
                                     summariesLoaded: false, now: now, calendar: calendar) == .hidden)
    }

    @Test func withGoalHomeShowsTheRingOfTheCurrentWeek() {
        let list = [workout(km: 5), workout(km: 30, daysAgo: 20)]
        let state = WeeklyGoalHome.state(history: history(.distance(km: 20)), showOnHome: true,
                                         summaries: list, now: now, calendar: calendar)
        guard case .ring(let progress, let goal, let streak, _) = state else {
            Issue.record("expected ring")
            return
        }
        #expect(goal == .distance(km: 20))
        #expect(progress.value == 5)
        #expect(!progress.met)
        #expect(streak == 0)
    }

    @Test func demoListFeedsTheRing() {
        let demo = RootView.currentList(isDemo: true, saved: [], examples: [
            DemoWorkoutGenerator.Workout(summary: workout(km: 25), samples: [])])
        let state = WeeklyGoalHome.state(history: history(.distance(km: 20)), showOnHome: true,
                                         summaries: demo, now: now, calendar: calendar)
        guard case .ring(let progress, _, let streak, _) = state else {
            Issue.record("expected ring")
            return
        }
        #expect(progress.met)
        #expect(streak == 1)
    }

    @Test func ringTexts() {
        let en = Locale(identifier: "en_US")
        #expect(WeeklyGoalHome.ringText(progress: WeeklyProgress(value: 12.46, goal: 20),
                                        goal: .distance(km: 20), locale: en) == "12.4 of 20 km")
        #expect(WeeklyGoalHome.ringText(progress: WeeklyProgress(value: 19.99, goal: 20),
                                        goal: .distance(km: 20), locale: en) == "19.9 of 20 km")
        #expect(WeeklyGoalHome.ringText(progress: WeeklyProgress(value: 95.4, goal: 120),
                                        goal: .time(minutes: 120), locale: en) == "95 of 120 min")
        #expect(WeeklyGoalHome.ringText(progress: WeeklyProgress(value: 2, goal: 3),
                                        goal: .workouts(3), locale: en) == "2 of 3 workouts")
        #expect(WeeklyGoalHome.ringText(progress: WeeklyProgress(value: 0, goal: 1),
                                        goal: .workouts(1), locale: en) == "0 of 1 workout")
    }

    @Test func streakTexts() {
        #expect(WeeklyGoalHome.streakLines(streak: 3, longest: 5) == ("3 weeks", "Longest: 5"))
        #expect(WeeklyGoalHome.streakLines(streak: 1, longest: 1) == ("1 week", "Longest: 1"))
        #expect(WeeklyGoalHome.streakLines(streak: 0, longest: 4) == ("0 weeks", "Longest: 4"))
        #expect(!WeeklyGoalHome.showsStreak(longest: 0))
        #expect(WeeklyGoalHome.showsStreak(longest: 1))
    }

    @Test func stepperRangesDefaultsAndSteps() {
        #expect(WeeklyGoalKind.off.defaultGoal == nil)
        #expect(WeeklyGoalKind.distance.defaultGoal == .distance(km: 20))
        #expect(WeeklyGoalKind.time.defaultGoal == .time(minutes: 120))
        #expect(WeeklyGoalKind.workouts.defaultGoal == .workouts(3))
        #expect(WeeklyGoalKind.distance.range == 1...150)
        #expect(WeeklyGoalKind.time.range == 10...900)
        #expect(WeeklyGoalKind.workouts.range == 1...14)
        #expect(WeeklyGoalKind.time.step == 10)
        #expect(WeeklyGoalKind.distance.step == 1)
        #expect(WeeklyGoalKind.distance.goal(value: 500) == .distance(km: 150))
        #expect(WeeklyGoalKind.workouts.goal(value: 0) == .workouts(1))
        #expect(WeeklyGoalKind(.time(minutes: 30)) == .time)
        #expect(WeeklyGoalKind(nil) == .off)
        #expect(WeeklyGoal.time(minutes: 30).intValue == 30)
    }

    @Test func stepsClampAndQuickValues() {
        #expect(WeeklyGoalKind.distance.stepped(20, direction: 1) == 21)
        #expect(WeeklyGoalKind.distance.stepped(1, direction: -1) == 1)
        #expect(WeeklyGoalKind.distance.stepped(150, direction: 1) == 150)
        #expect(WeeklyGoalKind.time.stepped(120, direction: -1) == 110)
        #expect(WeeklyGoalKind.time.stepped(10, direction: -1) == 10)
        #expect(WeeklyGoalKind.time.stepped(900, direction: 1) == 900)
        #expect(WeeklyGoalKind.workouts.stepped(14, direction: 1) == 14)
        #expect(WeeklyGoalKind.workouts.stepped(3, direction: -1) == 2)
        #expect(WeeklyGoalKind.distance.quickValues == [10, 15, 20, 30])
        #expect(WeeklyGoalKind.time.quickValues == [60, 120, 180, 300])
        #expect(WeeklyGoalKind.workouts.quickValues == [2, 3, 4, 5])
        #expect(WeeklyGoalKind.off.quickValues.isEmpty)
        for kind in [WeeklyGoalKind.distance, .time, .workouts] {
            #expect(kind.quickValues.allSatisfy { kind.range.contains($0) })
        }
    }

    @Test func settingsRowText() {
        #expect(WeeklyGoal.text(nil) == "Off")
        #expect(WeeklyGoal.text(.distance(km: 20)) == "20 km")
        #expect(WeeklyGoal.text(.time(minutes: 120)) == "120 min")
        #expect(WeeklyGoal.text(.workouts(3)) == "3 workouts")
        #expect(WeeklyGoal.text(.workouts(1)) == "1 workout")
    }

    @Test func settingTheGoalStoresHistoryInTheCurrentWeek() {
        let data = WeeklyGoalStorage.setting(.distance(km: 30), in: Data(), now: now, calendar: calendar)
        let again = WeeklyGoalStorage.setting(nil, in: data, now: now, calendar: calendar)
        #expect(WeeklyGoalStorage.decode(data).current(now: now, calendar: calendar) == .distance(km: 30))
        #expect(WeeklyGoalStorage.decode(again).entries.count == 1)
        #expect(WeeklyGoalStorage.decode(again).current(now: now, calendar: calendar) == nil)
        #expect(WeeklyGoalStorage.decode(Data()).entries.isEmpty)
    }

    @Test func deleteAllRemovesGoalKeys() async throws {
        let name = "WeeklyGoalRulesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(WeeklyGoalStorage.setting(.workouts(3), in: Data()), forKey: WeeklyGoalStorage.historyKey)
        defaults.set(false, forKey: WeeklyGoalStorage.showOnHomeKey)
        let manager = DeviceManager(ble: BLERower(defaultsSuite: name), strap: FakeHeartRateSensor(),
                                    bluetoothAllowed: true)
        try await SettingsView.deleteAllData(store: WorkoutStore(inMemory: true), deviceManager: manager,
                                             defaults: defaults, domain: name)
        #expect(defaults.object(forKey: WeeklyGoalStorage.historyKey) == nil)
        #expect(defaults.object(forKey: WeeklyGoalStorage.showOnHomeKey) == nil)
    }
}
