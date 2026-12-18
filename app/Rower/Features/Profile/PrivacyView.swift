import SwiftUI

/// The in-app privacy policy (NFR-13, NFR-25). The full text follows; until then it states the facts
/// the app already guarantees. Opened from the profile in onboarding and in Settings.
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("The full privacy policy is being written and will appear here. Until then, this is what the app does with your data.")
                Text("Your profile (year of birth, weight, sex, maximum and resting heart rate) and your workouts are stored on this device, and in your private iCloud only if you turn on Sync via iCloud. They are used for heart rate zones, calories and your history.")
                Text("Heart rate and weight are health data and receive special protection under the GDPR (Art. 9). The app never sends them to a server and has no account, advertising or tracking.")
                Text("Workouts are written to Apple Health only when you allow it, and you can turn that off at any time. The app does not read Health data.")
            }
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding()
        }
        .navigationTitle(Text("Privacy policy"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#if DEBUG
#Preview("Privacy policy") {
    NavigationStack { PrivacyView() }
}
#endif
