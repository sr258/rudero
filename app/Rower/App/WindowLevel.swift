#if os(macOS)
import AppKit
import SwiftUI

/// "Keep Window on Top" (UC-26 AC5): scene windows float above other apps when on.
@MainActor enum WindowLevel {
    static let key = "mac.keepWindowOnTop"
    private static var observer: NSObjectProtocol?

    /// Applies the stored choice to every window that becomes key (the first scene window at
    /// launch, later ones too). Called once from `RowerApp.init`, before any window exists, so it
    /// does not touch `NSApp` itself; the observer lives for the app's lifetime.
    static func install() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { applyToAll() }
        }
    }

    static func applyToAll() {
        let on = UserDefaults.standard.bool(forKey: key)
        // Titled windows only: scene windows, not menus, popovers or tooltips (their own levels
        // must not be reset to .normal).
        for window in NSApp.windows
        where window.styleMask.contains(.titled) && !window.isSheet && !(window is NSPanel) {
            let level: NSWindow.Level = on ? .floating : .normal
            if window.level != level { window.level = level }
        }
    }
}

struct KeepOnTopToggle: View {
    @AppStorage(WindowLevel.key) private var keepOnTop = false

    var body: some View {
        Toggle("Keep Window on Top", isOn: Binding(
            get: { keepOnTop },
            set: { keepOnTop = $0; WindowLevel.applyToAll() }))
    }
}
#endif
