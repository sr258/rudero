import Foundation
import os

/// The settings that follow the user to every device with sync on (UC-23 AC6, S10 Decision 9).
/// Every other key stays on this device.
enum SyncedSettings {
    static let tipNoteShownKey = "tips.noteShown"
    /// Cloud-only marker (not a defaults key, not mirrored): the date of the last "Delete Data on
    /// All Devices" (S10 F3). Lets a device that missed the removals drop its stale values instead
    /// of uploading them again as "local only".
    static let resetDateKey = "data.resetDate"

    /// Literal strings because the owning types are main-actor isolated;
    /// `SettingsCloudMirrorTests` checks them against `Backup.keys`.
    static let keys: Set<String> = [
        "profile.birthYear",
        "profile.weightKg",
        "profile.weightUnit",
        "profile.sex",
        "profile.maxHR",
        "profile.restingHR",
        "calories.source",
        "session.autoPause",
        "session.strokeRateSource",
        "announce.phaseSound",
        "announce.voice",
        "weeklyGoal.history",
        "weeklyGoal.showOnHome",
        "session.recentTargets",
        tipNoteShownKey,
    ]

    /// The allowlisted entries of `values`.
    static func allowlisted(_ values: [String: Any]) -> [String: Any] {
        values.filter { keys.contains($0.key) }
    }

    /// Turning sync on (S10 Decision 10): a key present in the cloud replaces the local value;
    /// a key present only locally is uploaded. Keys outside the allowlist are ignored.
    static func mergeOnEnable(local: [String: Any],
                              cloud: [String: Any]) -> (toLocal: [String: Any], toCloud: [String: Any]) {
        let cloud = allowlisted(cloud)
        let toCloud = allowlisted(local).filter { cloud[$0.key] == nil }
        return (cloud, toCloud)
    }

    /// After "Delete Data on All Devices" on another device (S10 F3): the local allowlisted keys
    /// that are no longer in the cloud and must be removed here, so a merge does not upload them
    /// again. Applies only to a reset newer than both this device's consent (a device that turned
    /// sync on later was not syncing then) and the last reset already applied. The tip flag stays.
    static func keysToDropAfterReset(local: [String: Any], cloud: [String: Any], resetDate: Date?,
                                     consentDate: Date?, appliedReset: Date?) -> Set<String> {
        guard let resetDate else { return [] }
        if let appliedReset, appliedReset >= resetDate { return [] }
        if let consentDate, consentDate > resetDate { return [] }
        return Set(allowlisted(local).keys).subtracting(cloud.keys).subtracting([tipNoteShownKey])
    }

    /// Property-list equality (`NSNumber`, `NSString`, `NSData`, ...); `nil` equals only `nil`.
    static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (a?, b?): (a as AnyObject).isEqual(b as AnyObject)
        default: false
        }
    }
}

/// The cloud side of the mirror: `NSUbiquitousKeyValueStore`, or an in-memory fake in tests.
protocol KeyValueCloud: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
    var dictionaryRepresentation: [String: Any] { get }
    @discardableResult func synchronize() -> Bool
}

/// The adapter: the system store already has exactly this interface.
extension NSUbiquitousKeyValueStore: KeyValueCloud {}

/// Mirrors the `SyncedSettings.keys` between this device's defaults and the iCloud key-value
/// store while sync is on (UC-23 AC6, S10 Decisions 9, 10). Created only in signed builds
/// (`CloudSync.cloudKitEnabled`, S10 Decision 2).
///
/// No echo: before a cloud value is written to the defaults, the snapshot takes it, so the
/// following local diff finds no change. Both notifications arrive on any thread and hop to
/// the main actor.
@MainActor
final class SettingsCloudMirror {
    private static let logger = Logger(subsystem: "de.rettig.rower", category: "SettingsCloudMirror")

    private let defaults: UserDefaults
    private let cloud: any KeyValueCloud
    /// The allowlisted defaults values as last seen or written by the mirror.
    private var snapshot: [String: Any] = [:]
    private var observers: [any NSObjectProtocol] = []

    var isRunning: Bool { !observers.isEmpty }

    init(defaults: UserDefaults, cloud: any KeyValueCloud) {
        self.defaults = defaults
        self.cloud = cloud
    }

    /// Merges once (cloud wins, local-only keys go up) and starts observing both sides.
    func start() {
        guard !isRunning else { return }
        snapshot = localValues()
        merge()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification,
                                            object: defaults, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.localChanged() }
        })
        observers.append(center.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud, queue: nil
        ) { [weak self] notification in
            let info = notification.userInfo
            let reason = info?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            let keys = info?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            Task { @MainActor in self?.cloudChanged(reason: reason, keys: keys) }
        })
    }

    /// "Delete Data on All Devices" (S10 F3): removes every synced setting except the tip flag from
    /// the cloud, sets the reset marker and records it as applied on this device. The mirror is
    /// stopped meanwhile, so the local wipe that follows is not pushed key by key.
    static func deleteSettingsOnAllDevices(cloud: any KeyValueCloud, defaults: UserDefaults, now: Date) {
        for key in CloudSyncRules.cloudSettingsKeysToDelete { cloud.removeObject(forKey: key) }
        cloud.set(now, forKey: SyncedSettings.resetDateKey)
        cloud.synchronize()
        defaults.set(now, forKey: CloudSyncKeys.appliedResetDate)
    }

    /// Stops observing; local and cloud values stay as they are.
    func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }

    /// Pushes allowlisted local changes and removals to the cloud.
    func localChanged() {
        guard isRunning else { return }
        let current = localValues()
        var changed = false
        for key in SyncedSettings.keys where !SyncedSettings.same(current[key], snapshot[key]) {
            if let value = current[key] {
                cloud.set(value, forKey: key)
            } else {
                cloud.removeObject(forKey: key)
            }
            changed = true
        }
        snapshot = current
        if changed { cloud.synchronize() }
    }

    /// Applies a change from another device (`didChangeExternallyNotification`).
    func cloudChanged(reason: Int?, keys: [String]) {
        guard isRunning else { return }
        Self.logger.info("Cloud change \(String(describing: reason), privacy: .public): \(keys.sorted().joined(separator: ","), privacy: .public)")
        switch reason {
        case NSUbiquitousKeyValueStoreServerChange:
            apply(keys: keys)
            if keys.contains(SyncedSettings.resetDateKey) { applyReset() }
        case NSUbiquitousKeyValueStoreInitialSyncChange:
            // The store read as empty before its first download: cloud values win now, and
            // local-only keys are uploaded again.
            apply(keys: keys)
            merge()
        case NSUbiquitousKeyValueStoreAccountChange:
            merge()
        case NSUbiquitousKeyValueStoreQuotaViolationChange:
            Self.logger.error("iCloud key-value quota exceeded")
        default:
            Self.logger.error("Unknown key-value change reason: \(String(describing: reason), privacy: .public)")
        }
    }

    // MARK: - Private

    private func localValues() -> [String: Any] {
        var values: [String: Any] = [:]
        for key in SyncedSettings.keys {
            if let value = defaults.object(forKey: key) { values[key] = value }
        }
        return values
    }

    /// Cloud → local for the changed allowlisted keys; a key missing in the cloud is removed.
    private func apply(keys: [String]) {
        for key in keys where SyncedSettings.keys.contains(key) {
            writeLocal(cloud.object(forKey: key), forKey: key)
        }
    }

    /// Drops local values that a "Delete Data on All Devices" elsewhere removed (S10 F3), and
    /// records the reset as applied.
    private func applyReset() {
        guard let resetDate = cloud.object(forKey: SyncedSettings.resetDateKey) as? Date else { return }
        let applied = defaults.object(forKey: CloudSyncKeys.appliedResetDate) as? Date
        let drop = SyncedSettings.keysToDropAfterReset(
            local: localValues(), cloud: cloud.dictionaryRepresentation, resetDate: resetDate,
            consentDate: defaults.object(forKey: CloudSyncKeys.consentDate) as? Date, appliedReset: applied)
        for key in drop { writeLocal(nil, forKey: key) }
        if applied.map({ $0 < resetDate }) ?? true {
            defaults.set(resetDate, forKey: CloudSyncKeys.appliedResetDate)
            Self.logger.info("Applied data reset of another device: \(drop.count, privacy: .public) settings removed")
        }
    }

    /// The reset marker first: without it, values removed on another device while this one did
    /// not observe would look "local only" here and be uploaded again.
    private func merge() {
        applyReset()
        let result = SyncedSettings.mergeOnEnable(local: localValues(), cloud: cloud.dictionaryRepresentation)
        for (key, value) in result.toLocal { writeLocal(value, forKey: key) }
        for (key, value) in result.toCloud { cloud.set(value, forKey: key) }
        cloud.synchronize()
    }

    /// Snapshot first, then the defaults: the following local diff sees no change (no echo).
    private func writeLocal(_ value: Any?, forKey key: String) {
        guard !SyncedSettings.same(value, defaults.object(forKey: key)) else {
            snapshot[key] = value
            return
        }
        snapshot[key] = value
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
