import SwiftUI

/// The "Workout" page (UC-32 AC3): Auto-pause (UC-08 AC3).
struct WorkoutSettingsSections: View {
    /// Pauses the clock after 10 s without a stroke; the session reads it when it starts.
    var autoPause = true
    var onSetAutoPause: (Bool) -> Void = { _ in }
    /// Section header in the Mac Training tab; the iOS page has none (Decision 8).
    var header: LocalizedStringKey? = nil

    var body: some View {
        if let header {
            Section { toggle } header: { Text(header) } footer: { footer }
        } else {
            Section { toggle } footer: { footer }
        }
    }

    private var toggle: some View {
        Toggle("Auto-pause", isOn: Binding(get: { autoPause }, set: { onSetAutoPause($0) }))
            .accessibilityIdentifier("settings.autoPause")
    }

    private var footer: some View {
        Text("Pauses the clock after 10 s without a stroke.")
    }
}

#if DEBUG
#Preview("Workout: auto-pause on") {
    NavigationStack { SettingsPageBuilder().page(.workout) }
}

#Preview("Workout: auto-pause off") {
    NavigationStack { SettingsPageBuilder(autoPause: false).page(.workout) }
}
#endif
