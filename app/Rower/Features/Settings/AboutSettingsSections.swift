import SwiftUI

/// The "About" page (UC-32 AC3): the version. The Mac About tab is its top level and also links the
/// privacy policy (the iOS overview has its own row).
struct AboutSettingsSections: View {
    var version: String
    var showsPrivacy = false

    /// The app's version string (`CFBundleShortVersionString`).
    nonisolated static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Section {
            LabeledContent("Version") { Text(verbatim: version) }
            if showsPrivacy {
                NavigationLink("Privacy policy") { PrivacyView() }
                    .accessibilityIdentifier("settings.about.privacy")
            }
        }
    }
}

#if DEBUG
#Preview("About") {
    NavigationStack { SettingsPageBuilder().page(.about) }
}
#endif
