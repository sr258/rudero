import SwiftUI

/// The delete actions of the "Data" section (UC-24 AC1, S10 F3).
enum DataDeletion: Equatable, Sendable {
    /// Sync on: deletes through sync, so every device with this iCloud account loses the data.
    case allDevices
    /// Sync on: local only; sync goes off, iCloud and the other devices keep the data.
    case resetThisDevice
    /// Sync off (or unsigned build, no account): local only.
    case deleteAll

    /// Only `allDevices` keeps sync on and reaches the other devices.
    var isLocal: Bool { self != .allDevices }
}

/// Pure rules of the "Data" section; unit-tested in `SettingsRulesTests`.
enum DataDeletionRules {
    /// With sync on, an available account and a store that really syncs, the section offers both
    /// actions; otherwise only the local "Delete All Data". The account is `.unsupportedBuild` in
    /// unsigned builds. With `launchError` the store runs locally although sync is on: deleting
    /// there would not be exported, and the next CloudKit launch would import everything again.
    static func choices(account: CloudAccount, isOn: Bool, launchError: Bool = false) -> [DataDeletion] {
        isOn && account == .available && !launchError ? [.allDevices, .resetThisDevice] : [.deleteAll]
    }

    /// Not during a session (UC-24 AC1), not while sync is switching (the wipe may reopen the
    /// store too, S10 review M1), not while a wipe runs.
    static func isEnabled(sessionActive: Bool, iCloudBusy: Bool, deleting: Bool) -> Bool {
        SettingsView.canDeleteAllData(sessionActive: sessionActive) && !iCloudBusy && !deleting
    }

    /// Defaults keys that survive the local wipe of this device (the values are restored after
    /// it). The tip flag always survives; `allDevices` keeps sync on, so the consent and the
    /// applied reset marker stay too. `recording.ownIDs` is written as an empty list afterwards.
    static func keptKeys(_ deletion: DataDeletion) -> Set<String> {
        switch deletion {
        case .allDevices:
            [SyncedSettings.tipNoteShownKey, CloudSyncKeys.syncEnabled, CloudSyncKeys.consentDate,
             CloudSyncKeys.appliedResetDate]
        case .resetThisDevice, .deleteAll:
            [SyncedSettings.tipNoteShownKey]
        }
    }

    static func rowTitle(_ deletion: DataDeletion) -> LocalizedStringKey {
        switch deletion {
        case .allDevices: "Delete Data on All Devices…"
        case .resetThisDevice: "Reset This Device…"
        case .deleteAll: "Delete All Data…"
        }
    }

    static func alertTitle(_ deletion: DataDeletion) -> LocalizedStringKey {
        switch deletion {
        case .allDevices: "Delete Data on All Devices?"
        case .resetThisDevice: "Reset This Device?"
        case .deleteAll: "Delete All Data?"
        }
    }

    static func confirmTitle(_ deletion: DataDeletion) -> LocalizedStringKey {
        deletion == .resetThisDevice ? "Reset" : "Delete"
    }

    static func identifier(_ deletion: DataDeletion) -> String {
        switch deletion {
        case .allDevices: "settings.deleteAllDevices"
        case .resetThisDevice: "settings.resetDevice"
        case .deleteAll: "settings.deleteAll"
        }
    }

    /// The confirmation text. The Health note follows where Health exists (UC-24 AC2).
    static func message(_ deletion: DataDeletion, healthAvailable: Bool, isMac: Bool) -> String {
        var parts: [String]
        switch deletion {
        case .allDevices:
            parts = [String(localized: "Workouts, intervals, programs, your profile and settings are deleted on this device and on all devices that sync with this iCloud account. This cannot be undone."),
                     String(localized: "Devices that are offline follow as soon as they are online. The rower and heart rate strap are forgotten on this device.")]
        case .resetThisDevice:
            parts = [String(localized: "All workouts, your profile and all settings on this device are deleted and sync is turned off. The rower and heart rate strap are forgotten."),
                     String(localized: "Your data in iCloud and on your other devices stays.")]
        case .deleteAll:
            parts = [String(localized: "All workouts, your profile and all settings on this device are deleted. The rower and heart rate strap are forgotten."),
                     isMac ? String(localized: "Data in iCloud stays; you can delete it in System Settings under Apple Account → iCloud.")
                         : String(localized: "Data in iCloud stays; you can delete it in the Settings app under Apple Account → iCloud.")]
        }
        if healthAvailable {
            parts.append(String(localized: "Workouts saved to Apple Health stay there; delete them in the Health app."))
        }
        return parts.joined(separator: " ")
    }

    /// The footer explains the two actions; the single local action needs none (its confirmation
    /// says where iCloud data is deleted).
    static func footer(_ choices: [DataDeletion]) -> LocalizedStringKey? {
        choices.contains(.allDevices)
            ? "Delete Data on All Devices also deletes it on your other devices that sync with this iCloud account. Reset This Device deletes only the data here and turns off sync."
            : nil
    }
}

/// The "Data" section: the delete actions with their confirmation, and progress while a wipe runs.
struct DataSettingsSection: View {
    var choices: [DataDeletion] = [.deleteAll]
    var canDelete = true
    /// The wipe that runs; its row shows progress and every row is disabled meanwhile.
    var deleting: DataDeletion? = nil
    /// The confirmation mentions Apple Health where it exists (UC-24 AC2).
    var healthAvailable = false
    /// The gallery opens this confirmation as the section appears.
    var confirmsOnAppear: DataDeletion? = nil
    /// Runs after the user confirmed.
    var onDelete: (DataDeletion) -> Void = { _ in }
    @State private var confirming: DataDeletion?

    var body: some View {
        Section {
            ForEach(choices, id: \.self) { deletion in
                // The confirmation sits on the first row only: one presenter for one state.
                if deletion == choices.first {
                    row(deletion)
                        .alert(DataDeletionRules.alertTitle(confirming ?? .deleteAll),
                               isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                               presenting: confirming) { deletion in
                            Button(DataDeletionRules.confirmTitle(deletion), role: .destructive) { onDelete(deletion) }
                            Button("Cancel", role: .cancel) {}
                        } message: { deletion in
                            Text(verbatim: DataDeletionRules.message(deletion, healthAvailable: healthAvailable,
                                                                     isMac: ICloudSettingRules.isMac))
                        }
                        .onAppear {
                            if let confirmsOnAppear { confirming = confirmsOnAppear }
                        }
                } else {
                    row(deletion)
                }
            }
        } header: {
            Text("Data")
        } footer: {
            if let footer = DataDeletionRules.footer(choices) {
                Text(footer)
            }
        }
    }

    private func row(_ deletion: DataDeletion) -> some View {
        HStack {
            Button(DataDeletionRules.rowTitle(deletion), role: .destructive) { confirming = deletion }
                .accessibilityIdentifier(DataDeletionRules.identifier(deletion))
            if deleting == deletion {
                Spacer()
                ProgressView()
            }
        }
        .disabled(!canDelete || deleting != nil)
    }
}

/// The "Data" page (UC-32 AC3): the delete actions; Debug builds add the backup rows.
struct DataSettingsSections: View {
    var choices: [DataDeletion] = [.deleteAll]
    var canDelete = true
    var deleting: DataDeletion? = nil
    var healthAvailable = false
    var confirmsOnAppear: DataDeletion? = nil
    var onDelete: (DataDeletion) -> Void = { _ in }
    #if DEBUG
    /// The backup rows need the app's store; the gallery leaves them out.
    var showsBackup = false
    #endif

    var body: some View {
        DataSettingsSection(choices: choices, canDelete: canDelete, deleting: deleting,
                            healthAvailable: healthAvailable, confirmsOnAppear: confirmsOnAppear,
                            onDelete: onDelete)
        #if DEBUG
        if showsBackup {
            BackupSection(canRestore: canDelete)
        }
        #endif
    }
}

extension View {
    /// The wipe failed (UC-24 AC1); shown while `message` is set. On the Settings container, so it
    /// also shows after the user left the Data page.
    func deleteFailedAlert(message: String?, onDismiss: @escaping () -> Void) -> some View {
        alert("Couldn't delete all data",
              isPresented: Binding(get: { message != nil }, set: { if !$0 { onDismiss() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: message ?? "")
        }
    }
}

#if DEBUG
#Preview("Data: sync off") {
    Form { DataSettingsSection() }
}

#Preview("Data: sync on, two actions") {
    Form { DataSettingsSection(choices: [.allDevices, .resetThisDevice]) }
}

#Preview("Data: deleting") {
    Form { DataSettingsSection(deleting: .deleteAll) }
}

#Preview("Data: resetting this device") {
    Form { DataSettingsSection(choices: [.allDevices, .resetThisDevice], deleting: .resetThisDevice) }
}
#endif
