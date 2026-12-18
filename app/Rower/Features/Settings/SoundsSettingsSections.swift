import SwiftUI

/// The "Sounds & Voice" page (UC-32 AC3): phase sounds and voice during interval workouts
/// (UC-10 AC3, S06 Decision 27).
struct SoundsSettingsSections: View {
    var phaseSound = true
    var onSetPhaseSound: (Bool) -> Void = { _ in }
    var voice = true
    var onSetVoice: (Bool) -> Void = { _ in }
    /// Section header in the Mac Training tab; the iOS page has none (Decision 8).
    var header: LocalizedStringKey? = nil

    /// The footer; names where better voices are downloaded (K19).
    static var announcementsFooter: String {
        #if os(iOS)
        String(localized: "Sounds and spoken phase changes during interval workouts. For a more natural voice, download an enhanced or premium voice in Settings → Accessibility → Spoken Content → Voices.")
        #else
        String(localized: "Sounds and spoken phase changes during interval workouts. For a more natural voice, download an enhanced or premium voice in System Settings → Accessibility → Spoken Content → System voice → Manage Voices.")
        #endif
    }

    var body: some View {
        if let header {
            Section { toggles } header: { Text(header) } footer: { Text(Self.announcementsFooter) }
        } else {
            Section { toggles } footer: { Text(Self.announcementsFooter) }
        }
    }

    @ViewBuilder private var toggles: some View {
        Toggle("Phase sounds", isOn: Binding(get: { phaseSound }, set: { onSetPhaseSound($0) }))
            .accessibilityIdentifier("settings.phaseSound")
        Toggle("Voice announcements", isOn: Binding(get: { voice }, set: { onSetVoice($0) }))
            .accessibilityIdentifier("settings.voice")
    }
}

#if DEBUG
#Preview("Sounds & Voice: both on") {
    NavigationStack { SettingsPageBuilder().page(.sounds) }
}

#Preview("Sounds & Voice: both off") {
    NavigationStack { SettingsPageBuilder(phaseSound: false, voice: false).page(.sounds) }
}
#endif
