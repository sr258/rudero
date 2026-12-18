import Foundation
import RowerKit

/// Storage and the single source function of the calorie setting (S09b Decision 8, 8a).
enum CalorieSettings {
    static let sourceKey = "calories.source"

    /// The stored choice; `.estimate` when absent or unreadable.
    static func preferred(defaults: UserDefaults) -> CalorieSource {
        defaults.string(forKey: sourceKey).flatMap(CalorieSource.init(rawValue:)) ?? .estimate
    }

    /// The only place that combines the setting and the profile: `.estimate` only when chosen and
    /// the profile is complete.
    static func effectiveSource(defaults: UserDefaults, year: Int) -> CalorieSource {
        CalorieSource.effective(preferred: preferred(defaults: defaults),
                                profile: Profile.stored(in: defaults), year: year)
    }

    /// Stores the choice at once; an unusable choice is ignored (`CalorieSettingRules.canSelect`).
    /// Returns whether it was stored.
    @discardableResult
    static func select(_ source: CalorieSource, defaults: UserDefaults, year: Int) -> Bool {
        guard CalorieSettingRules.canSelect(source, profile: Profile.stored(in: defaults), year: year) else {
            return false
        }
        defaults.set(source.rawValue, forKey: sourceKey)
        return true
    }

    /// What a session gets at Start: the calorie profile whenever it is complete (also with the
    /// source `.console`, so the estimate is stored anyway) and the effective source.
    static func sessionStart(defaults: UserDefaults, year: Int)
        -> (profile: CalorieProfile?, source: CalorieSource) {
        (Profile.stored(in: defaults).calorieProfile(in: year), effectiveSource(defaults: defaults, year: year))
    }
}

enum CalorieSettingRules {
    /// Console is always selectable; the estimate only with a complete profile.
    static func canSelect(_ source: CalorieSource, profile: Profile, year: Int) -> Bool {
        switch source {
        case .console: true
        case .estimate: profile.calorieProfile(in: year) != nil
        }
    }

    /// "Year of birth, weight and sex" for the fields still missing, in the order of the profile form.
    static func fieldList(_ missing: [CalorieField]) -> String {
        let names = missing.map { field -> String in
            switch field {
            case .birthYear: String(localized: "year of birth")
            case .weight: String(localized: "weight")
            case .sex: String(localized: "sex")
            }
        }
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        let head = names.dropLast().joined(separator: ", ")
        return String(localized: "\(head) and \(last)")
    }

    /// The footer line that names what the estimate still needs; `nil` once the profile is complete.
    static func missingFieldsFooter(profile: Profile) -> String? {
        let missing = profile.missingCalorieFields()
        guard !missing.isEmpty else { return nil }
        let list = fieldList(missing)
        return String(localized: "Needs \(list) in your profile.")
    }

    /// Label and segmented sex control share one line from this row width on (iPad, Mac, landscape).
    static let sexRowInlineMinWidth: CGFloat = 500

    static func sexRowIsInline(width: CGFloat) -> Bool { width >= sexRowInlineMinWidth }
}
