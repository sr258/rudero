import Foundation
import RowerKit
import SwiftUI

/// Weight unit chosen for display; the weight itself is always stored in kg (S05 Decision 1).
enum WeightUnit: String, CaseIterable, Identifiable {
    case kg, lb
    var id: String { rawValue }

    /// Region default: metric regions kg, others lb.
    static var regionDefault: WeightUnit {
        Locale.current.measurementSystem == .metric ? .kg : .lb
    }
}

enum ProfileKeys {
    static let birthYear = "profile.birthYear"
    static let weightKg = "profile.weightKg"
    static let maxHR = "profile.maxHR"
    static let restingHR = "profile.restingHR"
    static let weightUnit = "profile.weightUnit"
    static let sex = "profile.sex"
    static let onboardingCompleted = "onboarding.completed"
    /// "Later" (or Skip) on the onboarding Bluetooth step: Bluetooth waits for "Allow Bluetooth" on Home.
    static let bluetoothDeferred = "onboarding.bluetoothDeferred"
}

extension Profile {
    /// The profile as stored in `UserDefaults` (0 = unset).
    static func stored(in defaults: UserDefaults = .standard) -> Profile {
        func int(_ key: String) -> Int? { defaults.integer(forKey: key) > 0 ? defaults.integer(forKey: key) : nil }
        let weight = defaults.double(forKey: ProfileKeys.weightKg)
        return Profile(birthYear: int(ProfileKeys.birthYear), weightKg: weight > 0 ? weight : nil,
                       maxHROverride: int(ProfileKeys.maxHR), restingHR: int(ProfileKeys.restingHR),
                       sex: defaults.string(forKey: ProfileKeys.sex).flatMap(Sex.init(rawValue:)) ?? .notSpecified)
    }
}

/// The stored profile and weight unit as observed view state (`@AppStorage` underneath).
struct StoredProfile: DynamicProperty {
    @AppStorage(ProfileKeys.birthYear) private var birthYear = 0
    @AppStorage(ProfileKeys.weightKg) private var weightKg = 0.0
    @AppStorage(ProfileKeys.maxHR) private var maxHR = 0
    @AppStorage(ProfileKeys.restingHR) private var restingHR = 0
    @AppStorage(ProfileKeys.weightUnit) private var unitRaw = ""
    @AppStorage(ProfileKeys.sex) private var sexRaw = ""

    var profile: Profile {
        get {
            Profile(birthYear: birthYear > 0 ? birthYear : nil, weightKg: weightKg > 0 ? weightKg : nil,
                    maxHROverride: maxHR > 0 ? maxHR : nil, restingHR: restingHR > 0 ? restingHR : nil,
                    sex: Sex(rawValue: sexRaw) ?? .notSpecified)
        }
        nonmutating set {
            birthYear = newValue.birthYear ?? 0
            weightKg = newValue.weightKg ?? 0
            maxHR = newValue.maxHROverride ?? 0
            restingHR = newValue.restingHR ?? 0
            sexRaw = newValue.sex.rawValue
        }
    }

    var weightUnit: WeightUnit {
        get { WeightUnit(rawValue: unitRaw) ?? .regionDefault }
        nonmutating set { unitRaw = newValue.rawValue }
    }
}

enum CurrentYear {
    static var value: Int { Calendar.current.component(.year, from: Date()) }
}
