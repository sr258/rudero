import RowerKit
import SwiftUI

/// A one-tap target of the picker (UC-06 AC1/AC4, NFR-22): the number large, the unit small below
/// it ("10,000" / "m", "20:00" / "min"); selected with a 2 pt tint border and a tinted fill.
struct TargetTile: View {
    let target: SessionTarget
    var selected = false
    /// "Remove from Recent" in the context menu (long press, right click); `nil` for presets.
    var onRemove: (() -> Void)?
    var action: () -> Void = {}
    @Environment(\.calorieSource) private var calorieSource

    /// NFR-22: one-tap target height.
    static let height: CGFloat = 56
    static let cornerRadius: CGFloat = 10

    var body: some View {
        let parts = Self.parts(target, calorieSource: calorieSource)
        Button(action: action) {
            VStack(spacing: 0) {
                Text(verbatim: parts.number).font(.title3.monospacedDigit().bold())
                Text(parts.unit).font(.caption)
                    .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(selected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.fill.tertiary),
                        in: RoundedRectangle(cornerRadius: Self.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.tint, lineWidth: 2).opacity(selected ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Self.text(target, calorieSource: calorieSource)))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            if let onRemove {
                Button("Remove from Recent", systemImage: "minus.circle", role: .destructive, action: onRemove)
            }
        }
    }

    /// Number and unit of a tile. Time is shown as minutes:seconds ("60:00", not "1:00:00").
    nonisolated static func parts(_ target: SessionTarget, calorieSource: CalorieSource = .console,
                                  locale: Locale = .current) -> (number: String, unit: LocalizedStringKey) {
        switch target {
        case .time(let seconds): (minutesText(seconds), "min")
        case .distance(let meters): (LiveMetric.formatCount(meters, locale: locale), "m")
        case .calories(let kcal): (LiveMetric.formatCount(kcal, locale: locale), CalorieText.unitKey(calorieSource == .estimate))
        case .strokes(let count): (LiveMetric.formatCount(count, locale: locale), "strokes")
        case .intervals, .program: ("", "")
        }
    }

    /// The tile as one line ("2,000 m", "20:00 min"), for VoiceOver and the Start summary.
    nonisolated static func text(_ target: SessionTarget, calorieSource: CalorieSource = .console,
                                 locale: Locale = .current) -> String {
        switch target {
        case .time(let seconds):
            let number = minutesText(seconds)
            return String(localized: "\(number) min", locale: locale)
        case .distance(let meters):
            let number = LiveMetric.formatCount(meters, locale: locale)
            return String(localized: "\(number) m", locale: locale)
        case .calories(let kcal):
            return CalorieText.amountText(kcal, isEstimate: calorieSource == .estimate, locale: locale)
        case .strokes(let count):
            let number = LiveMetric.formatCount(count, locale: locale)
            return String(localized: "\(number) strokes", locale: locale)
        case .intervals, .program:
            return ""
        }
    }

    nonisolated private static func minutesText(_ seconds: Int) -> String {
        let rest = seconds % 60
        return "\(seconds / 60):" + (rest < 10 ? "0\(rest)" : "\(rest)")
    }
}

/// A personal best of the picker (I-29): the target value, the unit with the level, and the best
/// result, in three lines; selected like a `TargetTile`.
struct PersonalBestTile: View {
    let best: WorkoutSummary
    let level: Int?
    var selected = false
    var action: () -> Void = {}

    /// Natural height of the three lines at the default text size (measured 69 pt) plus the padding.
    static let height: CGFloat = 72

    var body: some View {
        let target = TargetPickerRules.target(of: best)
        Button(action: action) {
            VStack(spacing: 0) {
                Text(verbatim: TargetTile.parts(target).number).font(.title3.monospacedDigit().bold())
                Text(verbatim: TargetPickerRules.tileSecondLine(target, level: level)).font(.caption)
                    .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                Text(verbatim: TargetPickerRules.resultText(best)).font(.body.monospacedDigit())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            // Three lines: a tile whose text is scaled down in a narrow column (4 columns, landscape)
            // would otherwise come out shorter than its neighbours.
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .referenceBackground(selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: [TargetTile.text(target), TargetPickerRules.tileSecondLine(target, level: level),
                                            TargetPickerRules.resultText(best)].joined(separator: ", ")))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("picker.reference")
    }
}

/// A row of "Earlier workout" (I-29): date and level above the target on the left, the result on
/// the right. Rows sit directly in the section card like a grouped list (no tile fill); the selected
/// row gets the tile's tint fill and border.
struct EarlierWorkoutRow: View {
    let workout: WorkoutSummary
    let level: Int?
    var selected = false
    var action: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let target = TargetPickerRules.target(of: workout)
        let dateLine = TargetPickerRules.rowDateLine(workout, level: level)
        let result = TargetPickerRules.resultText(workout)
        Button(action: action) {
            Group {
                // One layout for every row of the list: the result beside the texts, below them only
                // at accessibility text sizes.
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        texts(dateLine, target)
                        Text(verbatim: result).font(.title3.monospacedDigit())
                    }
                } else {
                    HStack(spacing: 12) {
                        texts(dateLine, target)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        Text(verbatim: result).font(.title3.monospacedDigit())
                            .lineLimit(1).fixedSize()
                    }
                }
            }
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: TargetTile.height, alignment: .leading)
            .background(selected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: TargetTile.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: TargetTile.cornerRadius).strokeBorder(.tint, lineWidth: 2)
                    .opacity(selected ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: TargetTile.cornerRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: [dateLine, TargetTile.text(target), result].joined(separator: ", ")))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("picker.reference")
    }

    private func texts(_ dateLine: String, _ target: SessionTarget) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: dateLine).font(.subheadline)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Text(verbatim: TargetTile.text(target)).font(.title3.monospacedDigit().bold())
        }
        .multilineTextAlignment(.leading)
    }
}

private extension View {
    /// Tile look of the picker: tertiary fill, a 2 pt tint border and tinted fill when selected.
    func referenceBackground(selected: Bool) -> some View {
        background(selected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.fill.tertiary),
                   in: RoundedRectangle(cornerRadius: TargetTile.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: TargetTile.cornerRadius).strokeBorder(.tint, lineWidth: 2).opacity(selected ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: TargetTile.cornerRadius))
    }
}

#if DEBUG
#Preview("Target tiles") {
    HStack(spacing: 20) {
        TargetTile(target: .distance(meters: 10_000), selected: true)
        TargetTile(target: .time(seconds: 1_200))
        TargetTile(target: .strokes(1_200))
    }
    .frame(width: 280)
    .padding()
}

#Preview("Reference tiles") {
    let summaries = Fixtures.statisticsSummaries()
    VStack(spacing: 20) {
        HStack(spacing: 20) {
            PersonalBestTile(best: summaries.first { $0.target == .distance(meters: 2_000) }!, level: 10, selected: true)
            PersonalBestTile(best: summaries.first { $0.target == .distance(meters: 2_000) }!, level: nil)
        }
        EarlierWorkoutRow(workout: summaries[0], level: 10, selected: true)
        EarlierWorkoutRow(workout: summaries[1], level: nil)
    }
    .padding()
}
#endif
