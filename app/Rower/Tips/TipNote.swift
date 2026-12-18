import SwiftUI

/// The one-time note after the 10th saved workout (UC-25 AC3, S10 Decision 15).
enum TipNoteRules {
    static let threshold = 10

    /// Shown when the flag is unset and at least ten non-demo workouts are saved.
    static func shouldShow(savedNonDemoCount: Int, alreadyShown: Bool) -> Bool {
        !alreadyShown && savedNonDemoCount >= threshold
    }

    /// Returns `true` when the note is due and sets the synced `tips.noteShown` flag at once,
    /// so it never shows twice (also not on another device through the settings mirror).
    static func markShownIfDue(savedNonDemoCount: Int, defaults: UserDefaults = .standard) -> Bool {
        let shown = defaults.bool(forKey: SyncedSettings.tipNoteShownKey)
        guard shouldShow(savedNonDemoCount: savedNonDemoCount, alreadyShown: shown) else { return false }
        defaults.set(true, forKey: SyncedSettings.tipNoteShownKey)
        return true
    }
}

extension View {
    /// "Support the App" opens Settings on the tip page; "Not Now" only dismisses.
    func tipNoteAlert(isPresented: Binding<Bool>, onSupport: @escaping () -> Void) -> some View {
        alert("Enjoying Rudero?", isPresented: isPresented) {
            Button("Support the App", action: onSupport)
                .accessibilityIdentifier("tipNote.support")
            Button("Not Now", role: .cancel) {}
                .accessibilityIdentifier("tipNote.notNow")
        } message: {
            Text("Rudero is free and has no ads. If you like it, you can support it with a tip.")
        }
    }
}

#if DEBUG
#Preview("Tip note") {
    Text(verbatim: "Home")
        .tipNoteAlert(isPresented: .constant(true), onSupport: {})
}
#endif
