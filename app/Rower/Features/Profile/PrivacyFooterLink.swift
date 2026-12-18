import SwiftUI

/// The privacy policy link at the end of a Settings section footer (S11b fix round 1). It pushes
/// `PrivacyView` on the enclosing navigation stack. A view-destination link rather than
/// `navigationDestination(isPresented:)`: the footer lives inside a `Form`, a lazy container, where
/// Apple documents destination modifiers as unreliable.
struct PrivacyFooterLink: View {
    var body: some View {
        NavigationLink {
            PrivacyView()
        } label: {
            Text("Privacy policy")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .font(.footnote)
        .accessibilityIdentifier("settings.privacyLink")
    }
}

#if DEBUG
#Preview("Privacy footer link") {
    NavigationStack {
        Form {
            Section {
                Text(verbatim: "Row")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Footer text.")
                    PrivacyFooterLink()
                }
            }
        }
    }
}
#endif
