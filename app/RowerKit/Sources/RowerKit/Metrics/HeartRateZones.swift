/// Five heart rate zones as shares of the maximum heart rate (UC-21 AC2).
public struct HeartRateZones: Equatable, Sendable {
    public let maxHR: Int
    /// Lower bounds of zones 1…5 (index 0 = zone 1): 50, 60, 70, 80, 90 % of HRmax.
    public let lowerBounds: [Int]

    public init(maxHR: Int) {
        self.maxHR = maxHR
        lowerBounds = [0.5, 0.6, 0.7, 0.8, 0.9].map { Int((Double(maxHR) * $0).rounded()) }
    }

    /// Zone 1…5; `nil` below zone 1. Above HRmax counts as zone 5.
    public func zone(for bpm: Int) -> Int? {
        for zone in stride(from: 5, through: 1, by: -1) where bpm >= lowerBounds[zone - 1] {
            return zone
        }
        return nil
    }

    /// Range of a zone; zone 5 ends at HRmax, the others one below the next zone.
    public func range(of zone: Int) -> ClosedRange<Int> {
        let index = min(max(zone, 1), 5) - 1
        let lower = lowerBounds[index]
        let upper = index == 4 ? max(maxHR, lower) : lowerBounds[index + 1] - 1
        return lower...max(upper, lower)
    }

    /// Seconds per zone; index 0 = below zone 1, 1…5 = zones. Each sample with `hr` > 0
    /// counts as one second.
    public func secondsInZones(_ samples: [WorkoutSample]) -> [Int] {
        var seconds = [Int](repeating: 0, count: 6)
        for sample in samples {
            guard let hr = sample.hr, hr > 0 else { continue }
            seconds[zone(for: hr) ?? 0] += 1
        }
        return seconds
    }
}

/// Names of the five zones (UC-21 AC2); the app maps them to localized text.
public enum ZoneName: Equatable, Sendable {
    case veryLight, light, moderate, hard, maximum
}

extension HeartRateZones {
    /// Name of zone 1…5; out-of-range values are clamped.
    public static func name(of zone: Int) -> ZoneName {
        switch min(max(zone, 1), 5) {
        case 1: .veryLight
        case 2: .light
        case 3: .moderate
        case 4: .hard
        default: .maximum
        }
    }
}
