import SwiftUI

/// The sheet "Sync via iCloud?" shown when the switch is turned on (UC-23 AC1). Plain closures, so
/// the gallery shows it without CloudKit. "Turn On Sync" is the last item of the scrolling content,
/// not pinned (UX draft B1).
struct ICloudConsentView: View {
    var onTurnOn: () -> Void = {}
    var onCancel: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("What is synced:").bold()
                        + Text(verbatim: " ")
                        + Text("your saved workouts, intervals and programs, your profile and the settings that are not specific to this device.")
                    Text("Where:").bold()
                        + Text(verbatim: " ")
                        + Text("in your private iCloud database, operated by Apple. The developer has no access to it.")
                    Text("Turn it off:").bold()
                        + Text(verbatim: " ")
                        + Text("at any time with this switch. Data on this device stays.")
                    Text("If iCloud already has a profile and settings from another device, they replace the ones on this device.")
                        .foregroundStyle(.secondary)
                    Button(action: onTurnOn) {
                        Text("Turn On Sync").frame(maxWidth: .infinity, minHeight: 77)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("icloud.consent.turnOn")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(Text("Sync via iCloud?"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                        .accessibilityIdentifier("icloud.consent.cancel")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
    }
}

#if DEBUG
#Preview("iCloud consent") {
    ICloudConsentView()
}

#Preview("iCloud consent, 320 pt") {
    ICloudConsentView()
        .frame(width: 320, height: 568)
}
#endif
