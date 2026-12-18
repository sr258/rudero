/// The rower's personal data (UC-21). All values are optional.
public struct Profile: Equatable, Sendable {
    public var birthYear: Int?
    public var weightKg: Double?
    /// Manually entered maximum heart rate; wins over the formula.
    public var maxHROverride: Int?
    public var restingHR: Int?
    /// For the calorie estimate (UC-31).
    public var sex: Sex

    /// Year of birth: current year − 100 … current year − 10 (UC-21 AC1).
    public static func birthYearRange(in year: Int) -> ClosedRange<Int> {
        (year - 100)...(year - 10)
    }
    public static let maxHRRange = 100...230
    public static let restingHRRange = 30...120
    public static let weightRangeKg = 30...250
    /// Rounded inward so every pound value converts into 30–250 kg.
    public static let weightRangeLb = 67...551

    public init(birthYear: Int? = nil, weightKg: Double? = nil, maxHROverride: Int? = nil,
                restingHR: Int? = nil, sex: Sex = .notSpecified) {
        self.birthYear = birthYear
        self.weightKg = weightKg
        self.maxHROverride = maxHROverride
        self.restingHR = restingHR
        self.sex = sex
    }

    /// Never negative, even for a stored year after `year`.
    public func age(in year: Int) -> Int? {
        guard let birthYear else { return nil }
        return max(0, year - birthYear)
    }

    /// Override, else Tanaka: 208 − 0.7 × age (UC-21 AC1).
    public func maxHR(in year: Int) -> Int? {
        if let maxHROverride { return maxHROverride }
        guard let age = age(in: year) else { return nil }
        return Int((208 - 0.7 * Double(age)).rounded())
    }

    public func zones(in year: Int) -> HeartRateZones? {
        maxHR(in: year).map(HeartRateZones.init(maxHR:))
    }

    public static func pounds(fromKg kg: Double) -> Int {
        Int((kg * 2.20462).rounded())
    }

    public static func kg(fromPounds pounds: Int) -> Double {
        Double(pounds) / 2.20462
    }
}
