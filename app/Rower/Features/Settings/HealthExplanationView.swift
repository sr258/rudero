import SwiftUI

/// The "Save to Apple Health" explanation shown before the system permission dialog
/// (UC-22 AC1). Plain values and closures, so the gallery shows it without Health.
struct HealthExplanationView: View {
    var onContinue: () -> Void = {}
    var onCancel: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save to Apple Health")
                .font(.title2.bold())
            ScrollView {
                Text("Rudero saves each workout you keep to Apple Health as indoor rowing: start, duration, active energy, heart rate and, on iOS 18 or later, distance. Rudero does not read any Health data. You can turn this off at any time; workouts already in Health stay there.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Continue", action: onContinue)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("health.explanation.continue")
            Button("Cancel", role: .cancel, action: onCancel)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("health.explanation.cancel")
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 320)
        #endif
    }
}

#if DEBUG
#Preview("Health explanation") {
    HealthExplanationView()
}

#Preview("Health explanation, 320 pt") {
    HealthExplanationView()
        .frame(width: 320, height: 640)
}
#endif
