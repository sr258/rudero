import RowerKit
import SwiftUI

/// Time in each heart rate zone (UC-16 AC1): zone 5 at the top, then down to "below zone 1".
/// `seconds` has 6 entries as returned by `HeartRateZones.secondsInZones`.
struct HeartRateZonesView: View {
    let seconds: [Int]
    let zones: HeartRateZones

    var body: some View {
        let total = max(1, seconds.reduce(0, +))
        VStack(alignment: .leading, spacing: 8) {
            Text("Time in heart rate zones").font(.headline)
            ForEach([5, 4, 3, 2, 1, 0], id: \.self) { zone in
                let value = zone < seconds.count ? seconds[zone] : 0
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        label(zone)
                        Spacer()
                        Text(verbatim: LiveMetric.formatTime(.seconds(value))).monospacedDigit()
                    }
                    .font(.subheadline)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Capsule().fill(HeartRateZoneStyle.color(zone == 0 ? nil : zone))
                                .frame(width: proxy.size.width * Double(value) / Double(total))
                        }
                    }
                    .frame(height: 8)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("zones.view")
    }

    @ViewBuilder private func label(_ zone: Int) -> some View {
        if zone == 0 {
            Text("Below zone 1 · under \(zones.lowerBounds[0]) bpm")
        } else {
            let range = zones.range(of: zone)
            HStack(spacing: 6) {
                Circle().fill(HeartRateZoneStyle.color(zone)).frame(width: 10, height: 10)
                Text(verbatim: HeartRateZoneStyle.title(zone, range: range))
            }
        }
    }
}

#if DEBUG
#Preview("Zones") {
    HeartRateZonesView(seconds: [30, 120, 400, 700, 500, 84], zones: HeartRateZones(maxHR: 190)).padding()
}
#endif

/// The zones view below the values grid; hidden without HR samples or without HRmax (UC-16 AC1).
struct HeartRateZonesSection: View {
    let samples: [WorkoutSample]
    let zones: HeartRateZones?

    /// Seconds per zone to show, or `nil` when the section is hidden.
    static func secondsToShow(samples: [WorkoutSample], zones: HeartRateZones?) -> [Int]? {
        guard let zones else { return nil }
        let seconds = zones.secondsInZones(samples)
        return seconds.contains(where: { $0 > 0 }) ? seconds : nil
    }

    var body: some View {
        if let zones, let seconds = Self.secondsToShow(samples: samples, zones: zones) {
            HeartRateZonesView(seconds: seconds, zones: zones)
        }
    }
}
