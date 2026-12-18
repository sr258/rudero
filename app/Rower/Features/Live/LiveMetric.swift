import Foundation
import RowerKit
import SwiftUI

/// A value the live screen can show (UC-09 AC1, AC2).
enum LiveMetric: String, CaseIterable, Identifiable {
    case time, distance, pace, strokeRate, strokes, calories, heartRate

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .time: "Time"
        case .distance: "Distance"
        case .pace: "Pace"
        case .strokeRate: "Stroke rate"
        case .strokes: "Strokes"
        case .calories: "Calories"
        case .heartRate: "Heart rate"
        }
    }

    var unit: LocalizedStringKey? {
        switch self {
        case .time, .strokes: nil
        case .distance: "m"
        case .pace: "/500 m"
        case .strokeRate: "spm"
        case .calories: "kcal"
        case .heartRate: "bpm"
        }
    }

    /// The unit of the value in `snapshot`: "kcal (est.)" while calories show the heart rate estimate.
    func unit(in snapshot: SessionSnapshot) -> LocalizedStringKey? {
        self == .calories ? CalorieText.unitKey(snapshot.shownCalories.isEstimate) : unit
    }

    /// The metrics of the three compact slots. The hero is never repeated and no metric
    /// appears twice (UC-09 AC2): a slot that would duplicate one shows the next metric in
    /// `allCases` (wrapping around) that is not shown yet.
    static func compactSlots(hero: LiveMetric, selection: [LiveMetric]) -> [LiveMetric] {
        var shown: [LiveMetric] = [hero]
        var slots: [LiveMetric] = []
        let all = allCases
        for index in 0..<3 {
            let wanted = index < selection.count ? selection[index] : all[0]
            let start = all.firstIndex(of: wanted)!
            var candidate = wanted
            for offset in 0..<all.count {
                let c = all[(start + offset) % all.count]
                if !shown.contains(c) { candidate = c; break }
            }
            shown.append(candidate)
            slots.append(candidate)
        }
        return slots
    }

    /// The formatted value without its unit.
    func value(in snapshot: SessionSnapshot) -> String {
        switch self {
        case .time: Self.formatTime(snapshot.elapsed)
        case .distance: Self.formatCount(snapshot.distanceMeters)
        case .pace: Self.formatPace(snapshot.pace)
        case .strokeRate: Self.formatOptional(snapshot.strokeRate)
        case .strokes: Self.formatCount(snapshot.strokes)
        case .calories: Self.formatCount(snapshot.shownCalories.kcal)
        case .heartRate: Self.formatOptional(snapshot.heartRate)
        }
    }

    /// `m:ss`, or `h:mm:ss` from one hour on.
    static func formatTime(_ duration: Duration) -> String {
        let total = max(0, Int(duration.components.seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return "\(hours):" + twoDigits(minutes) + ":" + twoDigits(seconds)
        }
        return "\(minutes):" + twoDigits(seconds)
    }

    /// Time per 500 m as `m:ss`; `--:--` when unknown (UC-09 AC4).
    static func formatPace(_ pace: Duration?) -> String {
        guard let pace else { return "--:--" }
        return formatTime(pace)
    }

    /// Integer with the grouping of `locale` (`1,234`).
    static func formatCount(_ value: Int, locale: Locale = .current) -> String {
        value.formatted(.number.grouping(.automatic).locale(locale))
    }

    /// `--` when the console reports nothing.
    static func formatOptional(_ value: Int?, locale: Locale = .current) -> String {
        guard let value else { return "--" }
        return formatCount(value, locale: locale)
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
