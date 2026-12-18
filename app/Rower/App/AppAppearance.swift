import SwiftUI

/// The app's appearance (UC-32 AC6, S11c Decision 12): follows the system or is fixed light or dark.
/// Per device, not synced.
enum AppAppearance: String, CaseIterable, Hashable {
    case system, light, dark

    static let key = "display.appearance"

    /// An unknown or missing stored value reads as `.system`.
    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The overview row value (UC-32 AC6).
    var summary: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    /// For `.preferredColorScheme`; `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The appearance of the Picture in Picture window (UC-29 AC9c, S11c Decision 13).
enum PiPAppearance: String, CaseIterable, Hashable {
    case dark, light, likeApp

    static let key = "pip.appearance"

    /// An unknown or missing stored value reads as `.dark` (fresh install).
    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .dark
    }

    var title: LocalizedStringKey {
        switch self {
        case .dark: "Dark"
        case .light: "Light"
        case .likeApp: "Like app"
        }
    }

    /// The scheme the PiP frame is drawn in. "Like app" follows the app appearance, or the system
    /// scheme while the app follows the system.
    func scheme(app: AppAppearance, system: ColorScheme) -> ColorScheme {
        switch self {
        case .dark: .dark
        case .light: .light
        case .likeApp: app.colorScheme ?? system
        }
    }
}

/// The shape of the Picture in Picture window on the iPad (UC-29 AC9d, S11c Decision 14): the
/// standard 300 × 169 pt drawing or a 600 × 100 pt strip for the black bars of a video. Per device;
/// ignored and hidden on the iPhone and the Mac.
enum PiPFormat: String, CaseIterable, Hashable {
    case standard, wide

    static let key = "pip.format"

    /// An unknown or missing stored value reads as `.standard` (fresh install).
    init(stored: String?) {
        self = stored.flatMap(Self.init(rawValue:)) ?? .standard
    }

    var title: LocalizedStringKey {
        switch self {
        case .standard: "Standard"
        case .wide: "Wide"
        }
    }

    /// The Format row (Settings → Display, Display sheet) exists on the iPad only.
    static func isOffered(isPad: Bool) -> Bool { isPad }
}

/// Applies the stored app appearance to a scene's root (iOS window, Mac main and settings window);
/// sheets inherit it.
struct AppAppearanceModifier: ViewModifier {
    @AppStorage(AppAppearance.key) private var raw = AppAppearance.system.rawValue

    func body(content: Content) -> some View {
        let appearance = AppAppearance(stored: raw)
        content
            .preferredColorScheme(appearance.colorScheme)
            // `.preferredColorScheme(nil)` does not always return open sheets and other windows to the
            // system appearance (S11c risk table); the override is also set on the windows directly.
            .onAppear { appearance.applyToWindows() }
            .onChange(of: raw) { AppAppearance(stored: raw).applyToWindows() }
    }
}

extension AppAppearance {
    /// Sets the appearance on every window of the app (`.system` clears the override).
    @MainActor func applyToWindows() {
        #if os(iOS)
        let style: UIUserInterfaceStyle = switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
        #elseif os(macOS)
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        #endif
    }
}
