import RowerKit
import SwiftUI

/// Zone colours (S11c Decision 10, UC-09 AC5): grey, blue, green, orange, red, easy to tell apart.
/// The zone is always also shown as a number.
enum HeartRateZoneStyle {
    /// "Below zone 1" (time in zones) and no zone: lighter than zone 1.
    static let belowZone = Color.gray.opacity(0.4)

    static func color(_ zone: Int?) -> Color {
        switch zone {
        case 1: .gray
        case 2: .blue
        case 3: .green
        case 4: .orange
        case 5: .red
        default: belowZone
        }
    }

    /// Badge text colour with enough contrast on `color(_:)`: black on green and orange, white otherwise.
    static func textColor(_ zone: Int?) -> Color {
        switch zone {
        case 3, 4: .black
        default: .white
        }
    }

    /// Localized zone name (UC-21 AC2).
    static func name(_ zone: Int) -> String {
        switch HeartRateZones.name(of: zone) {
        case .veryLight: String(localized: "Very light")
        case .light: String(localized: "Light")
        case .moderate: String(localized: "Moderate")
        case .hard: String(localized: "Hard")
        case .maximum: String(localized: "Maximum")
        }
    }

    /// VoiceOver label of the heart rate value; without a zone just the value.
    static func accessibilityLabel(heartRate: Int, zone: Int?) -> String {
        guard let zone else { return String(localized: "Heart rate \(heartRate)") }
        return String(localized: "Heart rate \(heartRate), zone \(zone), \(name(zone))")
    }

    /// Row label "Zone 4 · Hard" (Settings).
    static func title(_ zone: Int) -> String {
        String(localized: "Zone \(zone) · \(name(zone))")
    }

    /// Row label "Zone 4 · Hard · 140–157 bpm" (time in zones).
    static func title(_ zone: Int, range: ClosedRange<Int>) -> String {
        String(localized: "Zone \(zone) · \(name(zone)) · \(range.lowerBound)–\(range.upperBound) bpm")
    }

    static let learnMoreURL = URL(string: "https://www.polar.com/en/guide/heart-rate-zones")!
}
