import CloudKit
import CoreData
import Foundation
import Observation
import os

/// The iCloud account as the iCloud section of Settings needs it (S10 Decision 4).
enum CloudAccount: Equatable, Sendable {
    case available
    /// No iCloud account, or iCloud is restricted on this device.
    case noAccount
    /// The status could not be determined right now; the UI behaves as if available.
    case unknown
    /// An unsigned build (agents, CI): CloudKit is never touched (S10 Decision 2).
    case unsupportedBuild

    init(_ status: CKAccountStatus) {
        switch status {
        case .available: self = .available
        case .noAccount, .restricted: self = .noAccount
        case .couldNotDetermine, .temporarilyUnavailable: self = .unknown
        @unknown default: self = .unknown
        }
    }
}

/// Pure rules of the iCloud sync (S10 Decisions 2, 4).
enum CloudSyncRules {
    /// The store mirrors to iCloud when the user consented on this device and the build can use
    /// CloudKit, independent of the account: the CloudKit store opens without one and waits.
    static func storeUsesCloudKit(consent: Bool, cloudKitEnabled: Bool) -> Bool {
        consent && cloudKitEnabled
    }

    /// The key-value keys "Delete Data on All Devices" removes: every synced setting except the
    /// tip flag, which survives every wipe (S10 F3).
    static var cloudSettingsKeysToDelete: Set<String> {
        SyncedSettings.keys.subtracting([SyncedSettings.tipNoteShownKey])
    }

    /// The error, or one of the per-record errors of a partial failure, says the iCloud storage is
    /// full. Also looks one level into `NSUnderlyingErrorKey`, where Core Data may wrap it.
    static func isQuotaExceeded(_ error: Error?) -> Bool {
        guard let error else { return false }
        if let ckError = error as? CKError {
            if ckError.code == .quotaExceeded { return true }
            if ckError.code == .partialFailure,
               ckError.partialErrorsByItemID?.values.contains(where: { ($0 as? CKError)?.code == .quotaExceeded }) == true {
                return true
            }
        }
        if let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? Error,
           !(underlying as NSError).isEqual(error as NSError) {
            return isQuotaExceeded(underlying)
        }
        return false
    }

    /// The upload problem after a mirroring event (S10 F1): any finished event failing with a
    /// full iCloud storage sets it, a later successful export clears it, everything else keeps it.
    static func uploadProblem(after event: CloudSyncEvent, current: CloudUploadProblem?) -> CloudUploadProblem? {
        guard event.finished else { return current }
        if event.quotaExceeded { return .quotaExceeded }
        if event.kind == .export && event.succeeded { return nil }
        return current
    }

    /// Info.plist key, set to `$(CODE_SIGNING_ALLOWED)` at build time (S10 Decision 2).
    static let infoKey = "RowerCloudKitEnabled"

    /// Unsigned builds (`CODE_SIGNING_ALLOWED=NO`) read `NO` and never create CloudKit objects:
    /// without the entitlement `CKContainer(identifier:)` raises an exception.
    static func cloudKitEnabled(infoValue: Any?) -> Bool {
        (infoValue as? String) == "YES"
    }
}

/// A problem with uploading to iCloud that the iCloud section shows (S10 F1).
enum CloudUploadProblem: Equatable, Sendable {
    /// The user's iCloud storage is full: CloudKit rejects every export.
    case quotaExceeded
}

/// The parts of an `NSPersistentCloudKitContainer.Event` the sync rules need; extracted on the
/// posting queue because the event object is not `Sendable`.
struct CloudSyncEvent: Equatable, Sendable {
    enum Kind: String, Sendable { case setup, `import`, export, unknown }

    var kind: Kind
    /// `false` for the "started" notification of an event (no end date yet).
    var finished: Bool
    var succeeded: Bool
    var errorDomain: String?
    var errorCode: Int?
    var quotaExceeded: Bool

    init(kind: Kind, finished: Bool = true, succeeded: Bool, error: Error? = nil) {
        self.kind = kind
        self.finished = finished
        self.succeeded = succeeded
        let nsError = error.map { $0 as NSError }
        errorDomain = nsError?.domain
        errorCode = nsError?.code
        quotaExceeded = CloudSyncRules.isQuotaExceeded(error)
    }

    init(_ event: NSPersistentCloudKitContainer.Event) {
        let kind: Kind = switch event.type {
        case .setup: .setup
        case .import: .import
        case .export: .export
        @unknown default: .unknown
        }
        self.init(kind: kind, finished: event.endDate != nil, succeeded: event.succeeded, error: event.error)
    }
}

/// Per-device consent keys in the standard defaults; never synced (S10 Decision 5).
enum CloudSyncKeys {
    static let syncEnabled = "icloud.syncEnabled"
    static let consentDate = "icloud.consentDate"
    /// The last "Delete Data on All Devices" this device applied or made (S10 F3).
    static let appliedResetDate = "icloud.appliedResetDate"
}

/// Recovery is per device (S10 Decision 8): only this device's unsaved workouts are offered.
enum RecoveryRules {
    /// The per-device set of unsaved workout ids (`[String]`, standard defaults, not synced).
    static let ownIDsKey = "recording.ownIDs"

    /// The ids of `ids` (unsaved workouts in the store) that this device recorded, in order.
    static func ownUnsaved(_ ids: [UUID], own: Set<UUID>) -> [UUID] {
        ids.filter { own.contains($0) }
    }

    /// The stored own set; `nil` when the key does not exist yet (one-time adoption).
    static func storedOwnIDs(_ defaults: UserDefaults?) -> Set<UUID>? {
        guard let strings = defaults?.object(forKey: ownIDsKey) as? [String] else { return nil }
        return Set(strings.compactMap(UUID.init(uuidString:)))
    }
}

/// The iCloud sync state of this device (UC-23): consent, account status and the store mode.
/// The store opens in its final mode at launch (`RowerApp`); only `setEnabled` switches it.
@MainActor @Observable
final class CloudSync {
    private static let logger = Logger(subsystem: "de.rettig.rower", category: "CloudSync")

    /// The build may use CloudKit (signed build, S10 Decision 2).
    var cloudKitEnabled: Bool
    var account: CloudAccount
    /// The user turned on "Sync via iCloud" on this device.
    var isOn: Bool
    /// The date of the last consent; kept when sync is turned off.
    var consentDate: Date?
    /// The store should sync but opening with CloudKit failed at launch; it runs locally.
    var launchError = false
    /// CloudKit rejected the last uploads (S10 F1); `nil` when there is no known problem.
    var uploadProblem: CloudUploadProblem?

    /// Start and stop of the settings mirror (UC-23 AC6); no-ops in unsigned builds, where the
    /// mirror is never created (S10 Decision 2). Tests replace them.
    @ObservationIgnored var mirrorStart: @MainActor () -> Void = {}
    @ObservationIgnored var mirrorStop: @MainActor () -> Void = {}
    /// "Delete Data on All Devices" in the key-value store (S10 F3); a no-op in unsigned builds,
    /// which never touch iCloud. Tests replace it.
    @ObservationIgnored var deleteCloudSettings: @MainActor () -> Void = {}

    @ObservationIgnored private let store: WorkoutStore
    @ObservationIgnored private let defaults: UserDefaults
    /// `start()` runs once per launch, also with several Mac windows (each runs the `.task`).
    @ObservationIgnored private var started = false
    /// `nonisolated(unsafe)`: written once in `init`, read only in the nonisolated `deinit`
    /// (an isolated deinit needs iOS 18.4); the token itself is never shared otherwise.
    @ObservationIgnored nonisolated(unsafe) private var accountObserver: (any NSObjectProtocol)?
    /// Same as `accountObserver`, for the CloudKit mirroring events (S10 F1).
    @ObservationIgnored nonisolated(unsafe) private var eventObserver: (any NSObjectProtocol)?

    init(store: WorkoutStore, defaults: UserDefaults = .standard, cloudKitEnabled: Bool) {
        self.store = store
        self.defaults = defaults
        self.cloudKitEnabled = cloudKitEnabled
        account = cloudKitEnabled ? .unknown : .unsupportedBuild
        isOn = defaults.bool(forKey: CloudSyncKeys.syncEnabled)
        consentDate = defaults.object(forKey: CloudSyncKeys.consentDate) as? Date
        if cloudKitEnabled {
            let mirror = SettingsCloudMirror(defaults: defaults, cloud: NSUbiquitousKeyValueStore.default)
            mirrorStart = { mirror.start() }
            mirrorStop = { mirror.stop() }
            deleteCloudSettings = {
                SettingsCloudMirror.deleteSettingsOnAllDevices(cloud: NSUbiquitousKeyValueStore.default,
                                                               defaults: defaults, now: Date())
            }
            accountObserver = NotificationCenter.default.addObserver(
                forName: .CKAccountChanged, object: nil, queue: nil
            ) { [weak self] _ in
                // Posted on a background queue: hop to the main actor (S09b lesson).
                Task { @MainActor in await self?.refreshAccount() }
            }
            // SwiftData's CloudKit mirroring posts these too; only signed builds register.
            eventObserver = NotificationCenter.default.addObserver(
                forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
            ) { [weak self] notification in
                guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
                let values = CloudSyncEvent(event)
                // Posted on a background queue: hop to the main actor (S09b lesson).
                Task { @MainActor in self?.handle(values) }
            }
        }
    }

    deinit {
        if let accountObserver { NotificationCenter.default.removeObserver(accountObserver) }
        if let eventObserver { NotificationCenter.default.removeObserver(eventObserver) }
    }

    /// A CloudKit mirroring event: logs failures and updates `uploadProblem`. Ignored while the
    /// store runs locally (a late event of the CloudKit store that was just closed).
    func handle(_ event: CloudSyncEvent) {
        guard store.usesCloudKit else { return }
        if event.finished, event.errorDomain != nil {
            let domain = event.errorDomain ?? "", code = event.errorCode ?? 0
            Self.logger.error("CloudKit \(event.kind.rawValue, privacy: .public) failed: \(domain, privacy: .public) \(code, privacy: .public), quota exceeded: \(event.quotaExceeded, privacy: .public)")
        }
        uploadProblem = CloudSyncRules.uploadProblem(after: event, current: uploadProblem)
    }

    /// Reads the Info.plist flag of the running app.
    static func bundleCloudKitEnabled(_ bundle: Bundle = .main) -> Bool {
        CloudSyncRules.cloudKitEnabled(infoValue: bundle.object(forInfoDictionaryKey: CloudSyncRules.infoKey))
    }

    /// Whether the store opens with CloudKit at launch, from the stored consent.
    static func storeUsesCloudKitAtLaunch(defaults: UserDefaults = .standard, cloudKitEnabled: Bool) -> Bool {
        CloudSyncRules.storeUsesCloudKit(consent: defaults.bool(forKey: CloudSyncKeys.syncEnabled),
                                         cloudKitEnabled: cloudKitEnabled)
    }

    /// After launch: the store's open result and the account status; starts the mirror when the
    /// store syncs.
    func start() async {
        guard !started else { return }
        started = true
        await store.opened()
        launchError = isOn && store.cloudKitFailed
        if store.usesCloudKit { mirrorStart() }
        await refreshAccount()
    }

    func refreshAccount() async {
        guard cloudKitEnabled else {
            account = .unsupportedBuild
            return
        }
        do {
            let status = try await CKContainer(identifier: WorkoutDatabase.cloudKitContainerID).accountStatus()
            account = CloudAccount(status)
        } catch {
            Self.logger.error("Account status failed: \(String(describing: error), privacy: .public)")
            account = .unknown
        }
    }

    /// Turns sync on or off on this device (UC-23 AC2, AC3). On: the store reopens with CloudKit
    /// first; the consent is stored only when that worked (`false` otherwise: switch stays off,
    /// store stays local). An unsigned build stores the consent and the store stays local. Off:
    /// keeps the consent date, the store reopens locally, local data stays.
    func setEnabled(_ on: Bool) async -> Bool {
        if on {
            if cloudKitEnabled {
                guard await store.reopen(cloudKit: true) else {
                    Self.logger.error("Turning on sync failed: the store opened locally")
                    return false
                }
            }
            let now = Date()
            defaults.set(true, forKey: CloudSyncKeys.syncEnabled)
            defaults.set(now, forKey: CloudSyncKeys.consentDate)
            isOn = true
            consentDate = now
            launchError = false
            mirrorStart()
        } else {
            defaults.set(false, forKey: CloudSyncKeys.syncEnabled)
            isOn = false
            launchError = false
            uploadProblem = nil
            mirrorStop()
            if store.usesCloudKit { await store.reopen(cloudKit: false) }
        }
        return true
    }

    /// "Reset This Device" and the local "Delete All Data" (S10 F3), before the wipe: the mirror
    /// stops, so the removals of the wipe are not pushed to iCloud. The store is not reopened here:
    /// `WorkoutStore.wipeLocally` releases it, removes its files and opens a fresh local store
    /// (S10 F5), so no deletion can ever be exported from the old file.
    func stopSyncForDeletion() async {
        mirrorStop()
    }

    /// "Delete Data on All Devices" (S10 F3), before the wipe: sync stays on. The mirror pauses
    /// while the local defaults are wiped; the synced settings are removed from iCloud directly,
    /// with the reset marker. The workouts are deleted through the store, which exports the
    /// deletions (later, when offline).
    func beginDeletionOnAllDevices() {
        mirrorStop()
        deleteCloudSettings()
    }

    /// After "Delete Data on All Devices": the mirror runs again while sync is on.
    func endDeletionOnAllDevices() {
        if isOn { mirrorStart() }
    }

    /// After a local wipe the switch is off and the consent is gone, in memory as in the defaults.
    func resetAfterWipe() {
        defaults.removeObject(forKey: CloudSyncKeys.syncEnabled)
        defaults.removeObject(forKey: CloudSyncKeys.consentDate)
        isOn = false
        consentDate = nil
        launchError = false
        uploadProblem = nil
    }
}
