import SwiftUI

/// The Display page (UC-32 AC6, S11c Decision 15): section "Appearance" with a segmented picker, and
/// on iPhone and iPad section "Picture in Picture" with its appearance. The Mac tab shows the first
/// section only (`showsPiP` false). The iPad adds the row "Format" (UC-29 AC9d, `showsFormat`).
struct DisplaySettingsSections: View {
    var appearance = AppAppearance.system
    var onSetAppearance: (AppAppearance) -> Void = { _ in }
    var showsPiP = false
    var pipAppearance = PiPAppearance.dark
    var onSetPipAppearance: (PiPAppearance) -> Void = { _ in }
    /// The Format row and the footer sentence about the wide strip (iPad only, `PiPFormat.isOffered`).
    var showsFormat = false
    var pipFormat = PiPFormat.standard
    var onSetPipFormat: (PiPFormat) -> Void = { _ in }

    var body: some View {
        Section("Appearance") {
            Picker("Appearance", selection: Binding(get: { appearance }, set: { onSetAppearance($0) })) {
                ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("settings.display.appearance")
        }
        if showsPiP {
            Section {
                Picker("Appearance", selection: Binding(get: { pipAppearance }, set: { onSetPipAppearance($0) })) {
                    ForEach(PiPAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings.display.pipAppearance")
                if showsFormat {
                    Picker("Format", selection: Binding(get: { pipFormat }, set: { onSetPipFormat($0) })) {
                        ForEach(PiPFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("settings.display.pipFormat")
                }
            } header: {
                Text("Picture in Picture")
            } footer: {
                if showsFormat {
                    Text("Dark suits most videos. Wide fits into the black bars of cinema-format films.")
                } else {
                    Text("Dark suits most videos.")
                }
            }
        }
    }
}

#if DEBUG
#Preview("Display page: system") {
    NavigationStack { SettingsPageBuilder().page(.display) }
}

#Preview("Display page: light, PiP like app") {
    NavigationStack { SettingsPageBuilder(appearance: .light, pipAppearance: .likeApp).page(.display) }
}

#Preview("Display page: dark") {
    NavigationStack { SettingsPageBuilder(appearance: .dark).page(.display) }
        .preferredColorScheme(.dark)
}

#Preview("Display page: iPad, PiP wide") {
    NavigationStack { SettingsPageBuilder(pipFormat: .wide, showsPipFormat: true).page(.display) }
}

#Preview("Mac tab Display") {
    MacSettingsTabContent(tab: .display, pages: SettingsPageBuilder(appearance: .dark)).frame(width: 520, height: 300)
}
#endif
