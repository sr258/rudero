import SwiftUI

/// Pure rules of the Apple Health setting (S06c Decisions 10, 11, 12); unit-tested in `RowerTests`.
enum HealthSettingRules {
    /// Turning on first explains what is saved until permission is granted (UC-22 AC1).
    static func showsExplanation(turningOn: Bool, needsExplanation: Bool) -> Bool {
        turningOn && needsExplanation
    }

    /// The one-time offer to save earlier workouts (UC-22 AC6).
    static func offersBackfill(authorization: HealthAuthorization, alreadyOffered: Bool, savedCount: Int) -> Bool {
        authorization == .authorized && !alreadyOffered && savedCount > 0
    }

    /// The section is hidden where Health is unavailable, e.g. on the Mac (UC-22 AC3).
    static func showsSection(_ state: HealthSettingState) -> Bool { state != .unavailable }

    /// The toggle shows on while enabled, also when permission is denied (UC-22 AC4).
    static func isOn(_ state: HealthSettingState) -> Bool { state == .on || state == .denied }

    /// The denied hint is the footer, only in `.denied` (UC-22 AC4).
    static func showsDeniedFooter(_ state: HealthSettingState) -> Bool { state == .denied }
}

extension View {
    /// The permission request failed; the setting stayed off (UC-22 AC1, AC7).
    func healthEnableFailedAlert(isPresented: Bool, onDismiss: @escaping () -> Void) -> some View {
        alert("Apple Health Not Turned On",
              isPresented: Binding(get: { isPresented }, set: { if !$0 { onDismiss() } })) {
            Button("OK", role: .cancel) {}
                .accessibilityIdentifier("health.enableFailed.ok")
        } message: {
            Text("The permission request did not appear. Try again.")
        }
    }

    /// The one-time earlier-workouts offer (UC-22 AC6), shown while `count` is set. It sits on
    /// the whole Form, not on a row: a lazy Form does not build rows that are scrolled away, and
    /// `refresh()` can set the offer as Settings appears.
    func healthBackfillAlert(count: Int?, onBackfill: @escaping () -> Void,
                             onDecline: @escaping () -> Void) -> some View {
        alert("Save earlier workouts?",
              isPresented: Binding(get: { count != nil }, set: { if !$0 { onDecline() } }),
              presenting: count) { count in
            Button("Save \(count) Workouts", action: onBackfill)
                .accessibilityIdentifier("health.backfill.save")
            Button("Not Now", role: .cancel) {}
                .accessibilityIdentifier("health.backfill.notNow")
        } message: { count in
            Text("Also save your \(count) earlier workouts to Apple Health?")
        }
    }
}

/// The "Apple Health" section of Settings (UC-22). Plain values and closures like the other
/// Settings sections; `SettingsView` maps `HealthSync` to them.
struct HealthSettingsSection: View {
    var state: HealthSettingState
    var needsExplanation: Bool
    var onToggle: (Bool) -> Void = { _ in }
    @State private var showingExplanation = false
    @State private var continued = false

    var body: some View {
        if HealthSettingRules.showsSection(state) {
            Section {
                Toggle("Save to Apple Health", isOn: Binding(
                    get: { HealthSettingRules.isOn(state) },
                    set: { turningOn in
                        if HealthSettingRules.showsExplanation(turningOn: turningOn, needsExplanation: needsExplanation) {
                            showingExplanation = true
                        } else {
                            onToggle(turningOn)
                        }
                    }))
                    .accessibilityIdentifier("settings.healthToggle")
                    // Enabling waits until the sheet is gone, so the system dialog and the
                    // earlier-workouts alert never race the sheet's dismissal.
                    .sheet(isPresented: $showingExplanation, onDismiss: {
                        if continued { onToggle(true) }
                        continued = false
                    }) {
                        HealthExplanationView(
                            onContinue: {
                                continued = true
                                showingExplanation = false
                            },
                            onCancel: { showingExplanation = false })
                    }
            } header: {
                Text("Apple Health")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if HealthSettingRules.showsDeniedFooter(state) {
                        Text("Rudero is not allowed to write to Apple Health. Allow it in the Health app: your profile > Apps > Rudero.")
                            .accessibilityIdentifier("settings.healthFooter")
                    }
                    Text("Each workout you keep is saved as indoor rowing with its start, duration, active energy, heart rate and, on iOS 18 or later, distance. Rudero reads nothing from Health.")
                    PrivacyFooterLink()
                }
            }
        }
    }
}

#if DEBUG
#Preview("Health: off") {
    Form { HealthSettingsSection(state: .off, needsExplanation: true) }
}

#Preview("Health: on") {
    Form { HealthSettingsSection(state: .on, needsExplanation: false) }
}

#Preview("Health: denied") {
    Form { HealthSettingsSection(state: .denied, needsExplanation: false) }
}

#Preview("Health: unavailable (hidden)") {
    Form { HealthSettingsSection(state: .unavailable, needsExplanation: true) }
}

#Preview("Health: enable failed") {
    Form { HealthSettingsSection(state: .off, needsExplanation: true) }
        .healthEnableFailedAlert(isPresented: true, onDismiss: {})
}

#Preview("Health: earlier workouts offer") {
    Form { HealthSettingsSection(state: .on, needsExplanation: false) }
        .healthBackfillAlert(count: 12, onBackfill: {}, onDecline: {})
}
#endif
