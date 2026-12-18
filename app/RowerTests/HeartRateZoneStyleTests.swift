import SwiftUI
import Testing
@testable import Rower

struct HeartRateZoneStyleTests {
    @Test func zoneColours() {
        let expected: [Color] = [.gray, .blue, .green, .orange, .red]
        for (i, color) in expected.enumerated() {
            #expect(HeartRateZoneStyle.color(i + 1) == color)
        }
        for zone in [nil, 0, 6] as [Int?] {
            #expect(HeartRateZoneStyle.color(zone) == HeartRateZoneStyle.belowZone)
        }
    }

    @Test func badgeTextColour() {
        for zone in [3, 4] { #expect(HeartRateZoneStyle.textColor(zone) == .black) }
        for zone in [1, 2, 5] { #expect(HeartRateZoneStyle.textColor(zone) == .white) }
        #expect(HeartRateZoneStyle.belowZone == Color.gray.opacity(0.4))
        #expect(HeartRateZoneStyle.textColor(nil) == .white)
    }

    @Test func zoneNamesAndRowLabels() {
        #expect([1, 2, 3, 4, 5].map(HeartRateZoneStyle.name) == ["Very light", "Light", "Moderate", "Hard", "Maximum"])
        #expect(HeartRateZoneStyle.title(4) == "Zone 4 · Hard")
        #expect(HeartRateZoneStyle.title(4, range: 140...157) == "Zone 4 · Hard · 140–157 bpm")
    }

    @Test func learnMoreOpensThePolarGuide() {
        #expect(HeartRateZoneStyle.learnMoreURL.absoluteString == "https://www.polar.com/en/guide/heart-rate-zones")
    }

    @Test func voiceOverLabel() {
        #expect(HeartRateZoneStyle.accessibilityLabel(heartRate: 150, zone: 4) == "Heart rate 150, zone 4, Hard")
        #expect(HeartRateZoneStyle.accessibilityLabel(heartRate: 150, zone: nil) == "Heart rate 150")
    }
}
