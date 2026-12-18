import RowerKit
import SwiftUI

/// The Metrics page (S11b Decision 7): stroke rate source (UC-09 AC4) and calorie source
/// (UC-31 AC2) as checkmark lists. The estimate is disabled and the footer names what is missing
/// while the profile is incomplete.
struct MetricsSettingsSections: View {
    var strokeRate: StrokeRateSource = .strokeCount
    var onSelectStrokeRate: (StrokeRateSource) -> Void = { _ in }
    /// The source calories use now (the effective one: `.console` while the profile is incomplete).
    var calorieSource: CalorieSource = .console
    var profile = Profile()
    var year = CurrentYear.value
    var onSelectCalorieSource: (CalorieSource) -> Void = { _ in }

    static func label(_ source: StrokeRateSource) -> LocalizedStringKey {
        switch source {
        case .strokeCount: "From stroke count"
        case .consoleSmoothed: "Console, smoothed"
        }
    }

    static func label(_ source: CalorieSource) -> LocalizedStringKey {
        switch source {
        case .console: "Console"
        case .estimate: "Heart rate estimate"
        }
    }

    var body: some View {
        Section {
            ForEach(StrokeRateSource.allCases, id: \.self) { option in
                OptionRow(label: Self.label(option), isSelected: option == strokeRate,
                          identifier: "settings.strokeRate.\(option.rawValue)") { onSelectStrokeRate(option) }
            }
        } header: {
            Text("Stroke rate")
        } footer: {
            Text("From stroke count is calculated by the app over the last 30 s and is the most accurate. Console, smoothed uses the rower's own value, averaged over 20 s; it can read high in the first minutes.")
        }
        Section {
            // Buttons, not a `Picker`: a picker ignores `.disabled` on its options, so "Heart rate
            // estimate" could be chosen with an incomplete profile (S09b verify finding).
            ForEach(CalorieSource.allCases, id: \.self) { option in
                OptionRow(label: Self.label(option), isSelected: option == calorieSource,
                          identifier: "settings.calories.\(option.rawValue)") { onSelectCalorieSource(option) }
                    .disabled(!CalorieSettingRules.canSelect(option, profile: profile, year: year))
            }
        } header: {
            Text("Calories")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let missing = CalorieSettingRules.missingFieldsFooter(profile: profile) {
                    Text(verbatim: missing)
                }
                Text("Estimated from your heart rate (Keytel et al. 2005). Not medical advice; can be off by about 20 %.")
            }
        }
    }
}

/// One option of a checkmark list: label left, checkmark at the chosen one.
private struct OptionRow: View {
    let label: LocalizedStringKey
    let isSelected: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

#if DEBUG
#Preview("Metrics: estimate") {
    Form { MetricsSettingsSections(calorieSource: .estimate, profile: Fixtures.profile, year: Fixtures.profileYear) }
}

#Preview("Metrics: console") {
    Form {
        MetricsSettingsSections(strokeRate: .consoleSmoothed, calorieSource: .console,
                                profile: Fixtures.profile, year: Fixtures.profileYear)
    }
}

#Preview("Metrics: estimate unavailable") {
    Form { MetricsSettingsSections(profile: Profile(birthYear: 1980), year: Fixtures.profileYear) }
}
#endif
