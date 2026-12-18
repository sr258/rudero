/// Sex for the calorie estimate (UC-21 AC1, UC-31 AC2).
public enum Sex: String, Sendable, CaseIterable {
    case notSpecified, female, male
}

/// Where calories come from (UC-31 AC2).
public enum CalorieSource: String, Codable, Sendable, CaseIterable {
    case console, estimate

    /// `.estimate` only when it is preferred and the profile is complete (UC-31 AC2).
    public static func effective(preferred: CalorieSource, profile: Profile, year: Int) -> CalorieSource {
        preferred == .estimate && profile.calorieProfile(in: year) != nil ? .estimate : .console
    }
}

/// The profile values the estimate needs; the sex is female or male.
public struct CalorieProfile: Equatable, Sendable {
    public var weightKg: Double
    public var age: Int
    public var sex: Sex

    public init(weightKg: Double, age: Int, sex: Sex) {
        self.weightKg = weightKg
        self.age = age
        self.sex = sex
    }
}

/// A profile field the estimate needs (UC-31 AC2).
public enum CalorieField: Sendable, CaseIterable {
    case birthYear, weight, sex
}

extension Profile {
    /// The values for the estimate; `nil` while year of birth, weight or sex is missing.
    public func calorieProfile(in year: Int) -> CalorieProfile? {
        guard missingCalorieFields().isEmpty, let age = age(in: year), let weightKg else { return nil }
        return CalorieProfile(weightKg: weightKg, age: age, sex: sex)
    }

    /// What is still missing for the estimate, in the order of the profile form.
    public func missingCalorieFields() -> [CalorieField] {
        var missing: [CalorieField] = []
        if birthYear == nil { missing.append(.birthYear) }
        if weightKg == nil { missing.append(.weight) }
        if sex == .notSpecified { missing.append(.sex) }
        return missing
    }
}

/// Energy expenditure from heart rate (Keytel et al. 2005, UC-31 AC3).
public enum CalorieEstimate {
    /// Below this heart rate the formula is not used (outside the range it was derived for).
    public static let minimumHeartRate = 90

    /// Active kcal per minute: Keytel minus the resting share (1 kcal per kg per hour), never
    /// negative.
    public static func activeKcalPerMinute(heartRate: Int, profile: CalorieProfile) -> Double {
        let hr = Double(heartRate)
        let age = Double(profile.age)
        let weight = profile.weightKg
        let total: Double
        switch profile.sex {
        case .male, .notSpecified:
            total = (-55.0969 + 0.6309 * hr + 0.1988 * weight + 0.2017 * age) / 4.184
        case .female:
            total = (-20.4022 + 0.4472 * hr - 0.1263 * weight + 0.074 * age) / 4.184
        }
        return max(0, total - weight / 60)
    }
}

/// Sums the estimate second by second (UC-31 AC3). The sum is kept as a fraction.
public struct CalorieEstimator: Equatable, Sendable {
    public let profile: CalorieProfile
    private var sum = 0.0
    public private(set) var usedFormula = false

    public init(profile: CalorieProfile) {
        self.profile = profile
    }

    /// One workout second. Without a heart rate, or below 90 bpm, the console's increase of
    /// that second counts instead.
    public mutating func addSecond(heartRate: Int?, consoleIncrease: Int) {
        if let heartRate, heartRate >= CalorieEstimate.minimumHeartRate {
            sum += CalorieEstimate.activeKcalPerMinute(heartRate: heartRate, profile: profile) / 60
            usedFormula = true
        } else {
            sum += Double(max(0, consoleIncrease))
        }
    }

    /// Whole kcal, rounded down.
    public var kcal: Int { Int(sum.rounded(.down)) }
}

/// Which calorie value a screen, export or Health shows (UC-31 AC5).
public enum CalorieDisplay {
    /// The estimate when the source is `.estimate` and one is stored, else the console value.
    public static func value(console: Int, estimate: Int?, source: CalorieSource) -> (kcal: Int, isEstimate: Bool) {
        if source == .estimate, let estimate { return (estimate, true) }
        return (console, false)
    }

    /// The workout part only.
    public static func workout(_ summary: WorkoutSummary, source: CalorieSource) -> (kcal: Int, isEstimate: Bool) {
        value(console: summary.calories, estimate: summary.estimatedCalories, source: source)
    }

    /// Workout plus cooldown, each part falling back to its console value.
    public static func whole(_ summary: WorkoutSummary, source: CalorieSource) -> (kcal: Int, isEstimate: Bool) {
        let w = workout(summary, source: source)
        guard let cooldown = summary.cooldown else { return w }
        let c = value(console: cooldown.calories, estimate: cooldown.estimatedCalories, source: source)
        return (w.kcal + c.kcal, w.isEstimate || c.isEstimate)
    }
}
