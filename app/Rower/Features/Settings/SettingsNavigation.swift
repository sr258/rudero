import SwiftUI

/// The tabs of the Mac settings window (S11b Decision 11, UC-32 AC4).
enum MacSettingsTab: String, CaseIterable, Hashable {
    case training, display, profile, devices, iCloud, data, about, support

    var title: LocalizedStringKey {
        switch self {
        case .training: "Training"
        case .display: "Display"
        case .profile: "Profile"
        case .devices: "Devices"
        case .iCloud: "iCloud"
        case .data: "Data"
        case .about: "About"
        case .support: "Support"
        }
    }

    var symbol: String {
        switch self {
        case .training: "figure.rower"
        case .display: "circle.lefthalf.filled"
        case .profile: "person.crop.circle"
        case .devices: "antenna.radiowaves.left.and.right"
        case .iCloud: "icloud"
        case .data: "externaldrive"
        case .about: "info.circle"
        case .support: "cup.and.saucer"
        }
    }
}

/// Which Mac settings tab shows, shared by the main window (tip note) and the settings window
/// (S11b Decision 12). Created once in `RowerApp`.
@Observable @MainActor final class SettingsNavigation {
    var macTab: MacSettingsTab = .training
    #if DEBUG
    /// A developer page asked for from the About tab; `RootView` pushes it and clears this.
    var developerRequest: DeveloperRoute?
    #endif

    /// The tip note opens Settings on the support tab (UC-25 AC3).
    func openForTipNote() { macTab = .support }

    /// The settings window closed: the next opening starts on Training.
    func reset() { macTab = .training }
}
