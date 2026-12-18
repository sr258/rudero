import SwiftUI

/// Pure rules of the iCloud section of Settings (UC-23 AC3, AC4); unit-tested in `RowerTests`.
enum ICloudSettingRules {
    /// The footer under the switch. Precedence: just turned off, no account (paused when on),
    /// launch error, iCloud storage full (S10 F1), normal text.
    static func footer(account: CloudAccount, isOn: Bool, justTurnedOff: Bool, launchError: Bool,
                       uploadProblem: CloudUploadProblem? = nil, isMac: Bool) -> LocalizedStringResource? {
        if justTurnedOff && !isOn {
            // Delete All Data is local only with sync off (S10 F3).
            return isMac ? "Copies of your data stay in iCloud. You can delete them in System Settings under Apple Account → iCloud."
                : "Copies of your data stay in iCloud. You can delete them in the Settings app under Apple Account → iCloud."
        }
        if !hasAccount(account) {
            if isOn { return "Sync is paused: no iCloud account." }
            return isMac ? "Sign in to iCloud in System Settings to sync."
                : "Sign in to iCloud in the Settings app to sync."
        }
        if isOn && launchError { return "Sync is paused: iCloud is not available right now." }
        if isOn && uploadProblem == .quotaExceeded {
            return isMac ? "Your iCloud storage is full. Workouts are not uploaded until you free up space in System Settings."
                : "Your iCloud storage is full. Workouts are not uploaded until you free up space in the Settings app."
        }
        return "Syncs your workouts, intervals, programs, profile and settings with your other devices through your private iCloud."
    }

    /// The switch is off-limits without an account, during a session (same rule as delete) and
    /// while turning sync on or off is still running (the store reopens).
    static func isToggleEnabled(account: CloudAccount, sessionActive: Bool, busy: Bool = false) -> Bool {
        hasAccount(account) && SettingsView.canDeleteAllData(sessionActive: sessionActive) && !busy
    }

    /// `.unknown` behaves as available; `.noAccount` and unsigned builds as "no account".
    private static func hasAccount(_ account: CloudAccount) -> Bool {
        account == .available || account == .unknown
    }

    static var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
}

/// Plain values of the iCloud section; `SettingsView` maps `CloudSync` to them.
struct ICloudSettingsState: Equatable {
    var account: CloudAccount = .available
    var isOn = false
    var launchError = false
    /// CloudKit rejected the uploads (S10 F1).
    var uploadProblem: CloudUploadProblem?
    /// Sync was turned off since Settings opened.
    var justTurnedOff = false
    /// Turning sync on failed: the alert shows.
    var enableFailed = false
    var sessionActive = false
    /// Turning sync on or off is running (store reopen); the switch is disabled meanwhile.
    var busy = false
}

extension View {
    /// Turning sync on failed; the switch stayed off (UC-23 AC4).
    func iCloudEnableFailedAlert(isPresented: Bool, onDismiss: @escaping () -> Void) -> some View {
        alert("Sync Not Turned On",
              isPresented: Binding(get: { isPresented }, set: { if !$0 { onDismiss() } })) {
            Button("OK", role: .cancel) {}
                .accessibilityIdentifier("icloud.enableFailed.ok")
        } message: {
            Text("Sync could not be turned on. Try again later.")
        }
    }
}

/// The "iCloud" section of Settings (UC-23). Turning on opens the consent sheet; the switch shows
/// on only after "Turn On Sync" succeeded (the state comes from `CloudSync`).
struct ICloudSettingsSection: View {
    var state: ICloudSettingsState
    /// Runs the enable after the sheet closed; the caller reports a failure through `state`.
    var onTurnOn: () -> Void = {}
    var onTurnOff: () -> Void = {}
    @State private var showingConsent = false
    @State private var confirmed = false

    var body: some View {
        Section {
            Toggle("Sync via iCloud", isOn: Binding(
                get: { state.isOn },
                set: { on in
                    if on { showingConsent = true } else { onTurnOff() }
                }))
                .disabled(!ICloudSettingRules.isToggleEnabled(account: state.account, sessionActive: state.sessionActive,
                                                             busy: state.busy))
                .accessibilityIdentifier("settings.icloudToggle")
                // Enabling waits until the sheet is gone: the store reopen and the failure alert
                // must not present while the sheet is still dismissing.
                .sheet(isPresented: $showingConsent, onDismiss: {
                    if confirmed { onTurnOn() }
                    confirmed = false
                }) {
                    ICloudConsentView(
                        onTurnOn: {
                            confirmed = true
                            showingConsent = false
                        },
                        onCancel: { showingConsent = false })
                    #if os(iOS)
                    .presentationDetents([.large])
                    #endif
                }
        } header: {
            Text("iCloud")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let footer = ICloudSettingRules.footer(
                    account: state.account, isOn: state.isOn, justTurnedOff: state.justTurnedOff,
                    launchError: state.launchError, uploadProblem: state.uploadProblem, isMac: ICloudSettingRules.isMac) {
                    Text(footer)
                        .accessibilityIdentifier("settings.icloudFooter")
                }
                PrivacyFooterLink()
            }
        }
    }
}

#if DEBUG
#Preview("iCloud: off") {
    Form { ICloudSettingsSection(state: ICloudSettingsState()) }
}

#Preview("iCloud: on") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(isOn: true)) }
}

#Preview("iCloud: no account") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(account: .noAccount)) }
}

#Preview("iCloud: paused, no account") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(account: .noAccount, isOn: true)) }
}

#Preview("iCloud: paused, unavailable") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(isOn: true, launchError: true)) }
}

#Preview("iCloud: storage full") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(isOn: true, uploadProblem: .quotaExceeded)) }
}

#Preview("iCloud: just turned off") {
    Form { ICloudSettingsSection(state: ICloudSettingsState(justTurnedOff: true)) }
}

#Preview("iCloud: enable failed") {
    Form { ICloudSettingsSection(state: ICloudSettingsState()) }
        .iCloudEnableFailedAlert(isPresented: true, onDismiss: {})
}
#endif
