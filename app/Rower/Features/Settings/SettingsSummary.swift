import RowerKit
import SwiftUI

/// The pages of Settings (UC-32 AC1, AC3). The raw values are the `-settingsRoute` launch argument.
enum SettingsRoute: String, Hashable, CaseIterable {
    case profile, weeklyGoal, workout, sounds, metrics, display, rower, strap, health, iCloud, data, support, about

    /// The page title, the same as the overview row.
    var title: LocalizedStringKey {
        switch self {
        case .profile: "Profile"
        case .weeklyGoal: "Weekly goal"
        case .workout: "Workout"
        case .sounds: "Sounds & Voice"
        case .metrics: "Metrics"
        case .display: "Display"
        case .rower: "Rower"
        case .strap: "Heart rate strap"
        case .health: "Apple Health"
        case .iCloud: "iCloud"
        case .data: "Data"
        case .support: "Support the App"
        case .about: "About"
        }
    }

    /// Accessibility identifier of the overview row.
    var rowIdentifier: String { "settings.row.\(rawValue)" }
}

/// The values on the right of the overview rows (UC-32 AC2); unit-tested in `SettingsSummaryTests`.
enum SettingsSummary {
    /// "46 y · 82 kg · HRmax 176": the parts that are set; "Not set" when none is.
    static func profile(_ profile: Profile, unit: WeightUnit, year: Int) -> String {
        var parts: [String] = []
        if let age = profile.age(in: year) { parts.append(String(localized: "\(age) y")) }
        if let kg = profile.weightKg {
            switch unit {
            case .kg: parts.append(String(localized: "\(Int(kg.rounded())) kg"))
            case .lb: parts.append(String(localized: "\(Profile.pounds(fromKg: kg)) lb"))
            }
        }
        if let maxHR = profile.maxHR(in: year) { parts.append(String(localized: "HRmax \(maxHR)")) }
        return parts.isEmpty ? String(localized: "Not set") : parts.joined(separator: " · ")
    }

    /// The same text as the goal dialog's Settings row: "20 km", "Off".
    static func weeklyGoal(_ goal: WeeklyGoal?) -> String { WeeklyGoal.text(goal) }

    static func workout(autoPause: Bool) -> String {
        autoPause ? String(localized: "Auto-pause") : String(localized: "Off")
    }

    static func sounds(phaseSound: Bool, voice: Bool) -> String {
        switch (phaseSound, voice) {
        case (true, true): String(localized: "On")
        case (true, false): String(localized: "Sounds only")
        case (false, true): String(localized: "Voice only")
        case (false, false): String(localized: "Off")
        }
    }

    static func display(_ appearance: AppAppearance) -> String { appearance.summary }

    static func rower(isDemo: Bool, rememberedName: String?) -> String {
        if isDemo { return String(localized: "Demo") }
        return rememberedName ?? String(localized: "None")
    }

    static func strap(name: String?, state: StrapState, heartRate: Int?) -> String {
        guard name != nil else { return String(localized: "None") }
        switch state {
        case .connected:
            if let heartRate { return String(localized: "\(heartRate) bpm") }
            return String(localized: "Connected")
        case .connecting, .none:
            return String(localized: "Connecting…")
        case .bluetoothOff, .unauthorized, .unavailable:
            return String(localized: "Not connected")
        }
    }

    static func health(_ state: HealthSettingState) -> String {
        state == .on ? String(localized: "On") : String(localized: "Off")
    }

    /// "Paused" while sync is on without an account or while iCloud was not available at launch.
    /// `.unknown` counts as an account, as in `ICloudSettingRules`.
    static func iCloud(_ state: ICloudSettingsState) -> String {
        guard state.isOn else { return String(localized: "Off") }
        let hasAccount = state.account == .available || state.account == .unknown
        return hasAccount && !state.launchError ? String(localized: "On") : String(localized: "Paused")
    }
}
