import Foundation
import RowerKit

/// What the Start button of the target picker would start (UC-06 AC4): a tile (recent or preset),
/// the custom value, or a reference workout of Personal best / Earlier workout (I-29).
/// Exactly one or none.
enum PickerSelection: Hashable {
    case tile(SessionTarget)
    case custom
    case reference(UUID)
}

/// Selection rules of the "choose, then Start" picker (UC-06 AC4), extracted from the view so they
/// can be tested.
enum TargetPickerRules {
    /// The newest recent target valid for the opponent, so repeating a workout stays one tap.
    static func initialSelection(recents: [SessionTarget], opponent: Opponent) -> PickerSelection? {
        OpponentRules.recents(recents, for: opponent).first.map { .tile($0) }
    }

    /// After an opponent change: a tile whose kind the opponent does not allow is cleared, and the
    /// custom value when `kind` (the kind before the change) is not allowed.
    static func selectionAfter(_ selection: PickerSelection?, opponent: Opponent, kind: TargetKind) -> PickerSelection? {
        let allowed = OpponentRules.kinds(for: opponent)
        switch selection {
        case .tile(let target):
            guard let tileKind = TargetKind.kind(of: target), allowed.contains(tileKind) else { return nil }
            return selection
        case .custom:
            return allowed.contains(kind) ? selection : nil
        case .reference:
            // A reference belongs to the opponent it was chosen under (I-29).
            return nil
        case nil:
            return nil
        }
    }

    /// Removing a recent target clears the selection when it was the selected tile (I-22).
    static func selectionAfter(removing target: SessionTarget, from selection: PickerSelection?) -> PickerSelection? {
        selection == .tile(target) ? nil : selection
    }

    /// Tapping a tile selects it and clears the typed custom value.
    static func tap(_ target: SessionTarget) -> (selection: PickerSelection, customText: String) {
        (.tile(target), "")
    }

    /// Focusing the custom value field or typing into it selects the custom value; otherwise
    /// (the text was cleared by a tile tap or a kind switch) the selection stays.
    static func selectionAfterCustomEdit(_ selection: PickerSelection?, text: String, focused: Bool) -> PickerSelection? {
        focused || !text.isEmpty ? .custom : selection
    }

    /// Digits of the typed value (grouping separators are ignored); `nil` when there are none.
    static func customValue(_ text: String) -> Int? {
        let digits = text.filter(\.isASCII).filter(\.isNumber).prefix(9)
        return digits.isEmpty ? nil : Int(digits)
    }

    /// The target Start would start; `nil` (Start disabled) without a selection or for an empty
    /// or out-of-range custom value. Time uses the minutes and seconds menus.
    static func startTarget(selection: PickerSelection?, kind: TargetKind, customText: String,
                            minutes: Int, seconds: Int) -> SessionTarget? {
        switch selection {
        case nil:
            return nil
        case .tile(let target):
            return target
        case .reference:
            return nil
        case .custom:
            let value = kind == .time ? minutes * 60 + seconds : customValue(customText)
            guard let value, kind.range.contains(value) else { return nil }
            return kind.target(value: value)
        }
    }

    /// One line above Start naming what starts: "2,000 m · Solo", "2,500 m · vs. 2:30 /500 m";
    /// "Choose a target" without a target.
    static func summary(target: SessionTarget?, choice: GhostChoice?, calorieSource: CalorieSource = .console,
                        locale: Locale = .current) -> String {
        guard let target else { return String(localized: "Choose a target", locale: locale) }
        let text = TargetTile.text(target, calorieSource: calorieSource, locale: locale)
        switch choice {
        case nil:
            return String(localized: "\(text) · Solo", locale: locale)
        case .fixedPace(let pace):
            let paceText = LiveMetric.formatTime(.seconds(pace))
            return String(localized: "\(text) · vs. \(paceText) /500 m", locale: locale)
        case .reference:
            return text
        }
    }

    // MARK: Personal best and Earlier workout (I-29)

    /// The reference workout the selection names, if it is among `candidates`.
    static func reference(for selection: PickerSelection?, in candidates: [WorkoutSummary]) -> WorkoutSummary? {
        guard case .reference(let id) = selection else { return nil }
        return candidates.first { $0.id == id }
    }

    /// The target Start starts for a reference: its own target (the distance for one without).
    static func target(of reference: WorkoutSummary) -> SessionTarget {
        reference.target ?? .distance(meters: reference.distanceMeters)
    }

    /// Personal bests grouped by target type, "Distance" first, only non-empty sections.
    static func sections(of bests: [(key: BestKey, best: WorkoutSummary)])
        -> [(kind: TargetKind, entries: [(key: BestKey, best: WorkoutSummary)])] {
        var result: [(kind: TargetKind, entries: [(key: BestKey, best: WorkoutSummary)])] = []
        for kind in [TargetKind.distance, TargetKind.time] {
            let entries = bests.filter { TargetKind.kind(of: $0.key.target) == kind }
            if !entries.isEmpty { result.append((kind: kind, entries: entries)) }
        }
        return result
    }

    /// Result of a reference: the time for a distance target, the metres for a time target.
    static func resultText(_ summary: WorkoutSummary, locale: Locale = .current) -> String {
        if case .time = summary.target {
            let meters = LiveMetric.formatCount(summary.distanceMeters, locale: locale)
            return String(localized: "\(meters) m", locale: locale)
        }
        return LiveMetric.formatTime(summary.elapsed)
    }

    /// Second line of a personal best tile: the unit, with the level when known ("m · Level 10").
    static func tileSecondLine(_ target: SessionTarget, level: Int?, locale: Locale = .current) -> String {
        let unit: String
        switch target {
        case .time: unit = String(localized: "min", locale: locale)
        default: unit = String(localized: "m", locale: locale)
        }
        guard let level else { return unit }
        return String(localized: "\(unit) · Level \(level)", locale: locale)
    }

    /// Date line of an earlier workout row: "3 Dec 2026 · Level 10" (without level only the date).
    static func rowDateLine(_ summary: WorkoutSummary, level: Int?, locale: Locale = .current,
                            timeZone: TimeZone = .current) -> String {
        let date = dateText(summary.startDate, locale: locale, timeZone: timeZone)
        guard let level else { return date }
        return String(localized: "\(date) · Level \(level)", locale: locale)
    }

    static func dateText(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, timeZone: timeZone)
        style.locale = locale
        return date.formatted(style)
    }

    /// Line above Start for a reference opponent: "2,000 m · Level 10 · vs. 8:25" (personal best),
    /// "2,000 m · vs. 3 Dec 2026" (earlier workout); "Choose a personal best" / "Choose a workout"
    /// without a selection.
    static func referenceSummary(opponent: Opponent, reference: WorkoutSummary?, level: Int?, locale: Locale = .current,
                                 timeZone: TimeZone = .current) -> String {
        guard let reference else {
            return opponent == .personalBest ? String(localized: "Choose a personal best", locale: locale)
                                             : String(localized: "Choose a workout", locale: locale)
        }
        let text = TargetTile.text(target(of: reference), locale: locale)
        if opponent == .personalBest {
            let result = resultText(reference, locale: locale)
            if let level { return String(localized: "\(text) · Level \(level) · vs. \(result)", locale: locale) }
            return String(localized: "\(text) · vs. \(result)", locale: locale)
        }
        let date = dateText(reference.startDate, locale: locale, timeZone: timeZone)
        return String(localized: "\(text) · vs. \(date)", locale: locale)
    }
}

/// Layout rules of the target picker (NFR-21/22), extracted from the view so they can be tested.
enum TargetPickerLayout {
    /// Readable width of the picker column on wide sheets (iPad, Mac).
    static let columnWidth: CGFloat = 600

    /// Two columns (settings and Start left, targets right) when the sheet is wide but short,
    /// as on an iPhone in landscape (NFR-21).
    static func twoColumns(width: CGFloat, height: CGFloat) -> Bool {
        width >= 600 && height < 500
    }

    /// The type control becomes a menu row where four segments cannot hold their titles.
    static func typeControlAsMenu(accessibilitySize: Bool) -> Bool { accessibilitySize }

    /// The two-column decision with the freeze of I-23: while the custom value field has focus the
    /// keyboard shrinks the sheet, and a changed layout would rebuild the field and drop the focus,
    /// so the previous decision stays. The first decision (no previous one) is always the proposed one.
    static func decision(previous: Bool?, proposed: Bool, customFocused: Bool) -> Bool {
        guard customFocused, let previous else { return proposed }
        return previous
    }

    /// Narrowest picker with 5 tile columns: 5 tiles of 80 pt (the 320 pt iPhone tile), 4 gaps of
    /// 20 pt and 40 pt of margins. iPad form sheets (540–580 pt) get 5 columns, iPhones (≤ 440 pt) 3.
    static let fiveColumnWidth: CGFloat = 520

    /// Fixed tile columns (UC-06 AC4): 3 on iPhone portrait (also 320 pt), 4 in the right column of
    /// the two-column landscape layout, 5 on iPad sheets and Mac windows, 1 at accessibility sizes.
    /// `width` is the width of the whole picker.
    static func columns(width: CGFloat, twoColumns: Bool, accessibilitySize: Bool) -> Int {
        if accessibilitySize { return 1 }
        if twoColumns { return 4 }
        return width >= fiveColumnWidth ? 5 : 3
    }

    /// Recent targets allowed for the opponent, any kind (UC-06 AC4); their own section, not mixed into the presets.
    static func recentItems(recents: [SessionTarget], opponent: Opponent) -> [SessionTarget] {
        OpponentRules.recents(recents, for: opponent)
    }

    /// Presets of the chosen kind (UC-06 AC1); demo mode adds the short ones.
    static func presetItems(kind: TargetKind, isDemo: Bool) -> [SessionTarget] {
        kind.presets(demo: isDemo)
    }
}
