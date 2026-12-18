import RowerKit
import SwiftUI

/// "Target reached" / "Workout complete" and the running cooldown (UC-08 AC8, S09e UX A and B).
///
/// Three layouts like the live screen: compact (iPhone portrait, narrow windows), rails (iPhone
/// landscape, short windows) and full (iPad, Mac). Finish and Cool down sit where End and Pause
/// sit on the live screen; the level row has the live screen's 96 pt controls. Fixed font sizes
/// (NFR-09 exempts the rowing screens).
struct CooldownView: View {
    let model: LiveModel

    private var snapshot: SessionSnapshot { model.snapshot }
    private var showsLevel: Bool { LiveCooldown.showsLevel(kind: model.kind) }
    private var level: Int { model.cooldown?.level ?? snapshot.level }

    private var isOffer: Bool {
        if case .offer = model.cooldown { return true }
        return false
    }

    /// The cooldown waits for its first stroke.
    private var isWaiting: Bool { !isOffer && snapshot.phase == .ready }

    /// "Cooldown level" on the offer (the target line above names the end level), "Level" during it.
    private var levelCaption: LocalizedStringKey {
        isOffer && Self.longLevelCaption(width: width) ? "Cooldown level" : "Level"
    }

    /// Width of the screen, set by `body` for its layouts (only the level caption depends on it).
    private var width: CGFloat = 400

    init(model: LiveModel) { self.model = model }

    /// "Cooldown level" needs more than the 56 pt a 320 pt phone leaves between − and +. A pure rule of
    /// the width: a `ViewThatFits` inside the layouts' candidates crashed Home (S09d, stack overflow).
    static func longLevelCaption(width: CGFloat) -> Bool { width >= 360 }

    var body: some View {
        GeometryReader { geometry in
            sized(geometry.size.width).layouts(for: geometry.size)
        }
    }

    private func sized(_ width: CGFloat) -> Self {
        var copy = self
        copy.width = width
        return copy
    }

    @ViewBuilder private func layouts(for size: CGSize) -> some View {
        switch LiveView.layout(for: size) {
        case .compact: compactLayout
        case .rails: railsLayout(width: size.width)
        case .full: fullLayout(size: size)
        }
    }

    // MARK: Content pieces

    private var title: LocalizedStringKey {
        if case .offer(.workoutComplete, _, _, _, _) = model.cooldown { return "Workout complete" }
        return "Target reached"
    }

    private var result: WorkoutSummary? {
        if case .offer(_, let result, _, _, _) = model.cooldown { return result }
        return nil
    }

    /// Status line and hero, one element for the accessibility identifier of the running cooldown.
    private func header(titleFont: Font, heroSize: CGFloat, spacing: CGFloat) -> some View {
        VStack(spacing: spacing) {
            statusLine(font: titleFont)
            targetLine
            hero(size: heroSize)
        }
    }

    @ViewBuilder private func statusLine(font: Font) -> some View {
        if isOffer {
            Label(title, systemImage: "checkmark.circle.fill")
                .font(font.bold()).foregroundStyle(.teal)
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("cooldown.offer")
        } else if snapshot.phase == .ready {
            Text("Row easily to cool down").font(font.bold()).foregroundStyle(.teal)
                .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
        } else {
            Text("Cooldown").font(font.bold()).foregroundStyle(.teal)
        }
    }

    /// "2,000 m · Level 10": the target and the level the workout ended on.
    @ViewBuilder private var targetLine: some View {
        if case .offer(_, let result, _, _, let endLevel) = model.cooldown, let target = result.target {
            Group {
                if showsLevel {
                    TargetPickerView.label(target, calorieSource: result.calorieSource ?? .console) + Text(verbatim: " · ") + Text("Level \(endLevel)")
                } else {
                    TargetPickerView.label(target, calorieSource: result.calorieSource ?? .console)
                }
            }
            .font(.title3).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var heroMetric: LiveMetric {
        result.map { CooldownSectionRules.hero(for: $0.target) } ?? .time
    }

    private var heroValue: String {
        result.map { CooldownSectionRules.heroValue(heroMetric, result: $0) } ?? LiveMetric.time.value(in: snapshot)
    }

    private func hero(size: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(heroMetric.title).font(.headline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: heroValue)
                    .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.3)
                if let unit = heroMetric.unit(in: snapshot) { Text(unit).font(.title3).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private struct Value: Identifiable {
        let title: LocalizedStringKey
        let text: String
        let unit: LocalizedStringKey?
        var id: String { text + String(describing: title) }
    }

    /// Averages of the frozen result, or the values of the running cooldown (all count the cooldown only).
    private var values: [Value] {
        if let result {
            return [
                Value(title: "Average pace", text: LiveMetric.formatPace(result.averagePace), unit: "/500 m"),
                Value(title: "Average stroke rate", text: LiveMetric.formatOptional(result.averageSPM), unit: "spm"),
                Value(title: "Average heart rate", text: LiveMetric.formatOptional(result.averageHR), unit: "bpm"),
            ]
        }
        return [LiveMetric.distance, .strokes, .calories, .heartRate].map {
            Value(title: $0.title, text: $0.value(in: snapshot), unit: $0.unit(in: snapshot))
        }
    }

    private func valueGrid(_ values: [Value], columns: Int, size: CGFloat, spacing: CGFloat = 12) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .top), count: columns), spacing: spacing) {
            ForEach(values) { value in
                VStack(spacing: 0) {
                    Text(value.title).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    Text(verbatim: value.text)
                        .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.3)
                    if let unit = value.unit { Text(unit).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var hint: some View {
        Text("Ends after 10 s without a stroke.")
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }

    // MARK: Controls

    private func levelButton(up: Bool, minHeight: CGFloat = LiveView.rowingControl) -> some View {
        Button(action: up ? model.onLevelUp : model.onLevelDown) {
            Image(systemName: up ? "plus" : "minus").font(.system(size: 36, weight: .bold))
        }
        .buttonStyle(RailButtonStyle(prominent: false, minHeight: minHeight, fills: true))
        .disabled(up ? !model.canLevelUp : !model.canLevelDown)
        .accessibilityLabel(up ? Text("Increase level") : Text("Decrease level"))
    }

    private func levelValue(size: CGFloat, caption: LocalizedStringKey) -> some View {
        VStack(spacing: 0) {
            Text(caption).lineLimit(1)
            .font(.subheadline).foregroundStyle(.secondary)
            Text(verbatim: "\(level)")
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
    }

    /// − value + in one row (96 pt buttons, 20 pt gaps).
    private func levelRow(caption: LocalizedStringKey, fills: Bool,
                          height: CGFloat = LiveView.rowingControl) -> some View {
        HStack(spacing: LiveView.railGap) {
            levelButton(up: false, minHeight: height).frame(width: LiveView.rowingControl)
            levelValue(size: 44, caption: caption).frame(minWidth: 56, maxWidth: fills ? .infinity : nil)
            levelButton(up: true, minHeight: height).frame(width: LiveView.rowingControl)
        }
        .frame(height: height)
    }

    private func finishButton(height: CGFloat = LiveView.rowingControl, fills: Bool = false) -> some View {
        Button(action: model.onFinish) {
            Text("Finish").font(.title3.bold()).lineLimit(1)
        }
        .buttonStyle(RailButtonStyle(prominent: !isOffer, minHeight: height, fills: fills))
        .modifier(FinishShortcut(isOffer: isOffer))
        .accessibilityIdentifier("cooldown.finish")
    }

    private func coolDownButton(height: CGFloat = LiveView.rowingControl, fills: Bool = false,
                                rail: Bool = false) -> some View {
        Button(action: model.onCoolDown) {
            Text("Cool down").font(rail ? .title3.bold() : .title2.bold())
                .lineLimit(rail ? 2 : 1).minimumScaleFactor(0.6).multilineTextAlignment(.center)
                .padding(.horizontal, rail ? 10 : 0)
        }
        .buttonStyle(RailButtonStyle(prominent: true, minHeight: height, fills: fills))
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("cooldown.coolDown")
    }

    /// Return finishes a running cooldown; at the offer Return cools down and Esc finishes.
    private struct FinishShortcut: ViewModifier {
        let isOffer: Bool
        func body(content: Content) -> some View {
            if isOffer {
                content.keyboardShortcut(.cancelAction)
            } else {
                content.keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Finish beside Cool down (offer) or Finish alone across the width (cooldown).
    private func buttonRow(finishWidth: CGFloat, height: CGFloat = LiveView.rowingControl) -> some View {
        HStack(spacing: LiveView.railGap) {
            if isOffer {
                finishButton(height: height).frame(width: finishWidth)
                coolDownButton(height: height)
            } else {
                finishButton(height: height)
            }
        }
        .frame(height: height)
    }

    // MARK: Compact (iPhone portrait, narrow windows)

    private var compactLayout: some View {
        ViewThatFits(in: .vertical) {
            compactContent(.regular)
            compactContent(.short)
            compactContent(.shortest)
            minimalContent
        }
    }

    /// Sizes of the compact layout: the full sizes, then smaller hero and values for 320 × 568, then
    /// 77 pt controls (NFR-22 minimum) for short frames like 320 × 480 (UC-26).
    struct CompactSize {
        var titleFont: Font
        var hero: CGFloat
        var value: CGFloat
        var control: CGFloat
        var gap: CGFloat

        @MainActor static let regular = CompactSize(titleFont: .title2, hero: 96, value: 32, control: LiveView.rowingControl, gap: 8)
        @MainActor static let short = CompactSize(titleFont: .title2, hero: 64, value: 26, control: LiveView.rowingControl, gap: 4)
        @MainActor static let shortest = CompactSize(titleFont: .title3, hero: 52, value: 24, control: 77, gap: 4)
    }

    private func compactContent(_ size: CompactSize) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: size.gap)
            header(titleFont: size.titleFont, heroSize: size.hero, spacing: size.gap / 2)
                .modifier(ActiveIdentifier(isActive: !isOffer, isWaiting: isWaiting))
            Spacer(minLength: size.gap)
            valueGrid(values, columns: isOffer ? 3 : 2, size: size.value, spacing: size.gap == 8 ? 12 : 8)
            Spacer(minLength: size.gap)
            hint
            Spacer(minLength: size.gap + 4)
            if showsLevel {
                levelRow(caption: levelCaption, fills: true, height: size.control)
                Spacer(minLength: size.control < LiveView.rowingControl ? 12 : LiveView.railGap)
            }
            buttonRow(finishWidth: LiveView.compactEndWidth, height: size.control)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// One row "Target reached · 7:52" or "Cooldown · 1:23 · 240 m", the level row and the
    /// buttons: for frames too short for the full content (UC-26).
    private var minimalContent: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            minimalRow
                .font(.title3.bold())
                .lineLimit(1).minimumScaleFactor(0.5)
                .modifier(ActiveIdentifier(isActive: !isOffer, isWaiting: isWaiting))
                .modifier(OfferIdentifier(isOffer: isOffer))
            hint
            Spacer(minLength: 0)
            if showsLevel {
                HStack(spacing: LiveView.railGap) {
                    levelButton(up: false, minHeight: 60).frame(width: 60, height: 60)
                    levelValue(size: 36, caption: levelCaption).frame(minWidth: 56, maxWidth: .infinity)
                    levelButton(up: true, minHeight: 60).frame(width: 60, height: 60)
                }
            }
            HStack(spacing: LiveView.railGap) {
                if isOffer {
                    finishButton(height: 77).frame(width: 100)
                    coolDownButton(height: 77)
                } else {
                    finishButton(height: 77)
                }
            }
            .frame(height: 77)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var minimalRow: Text {
        // Before the first stroke the row asks to row, like the status line of the larger layouts.
        if isWaiting { return Text("Row easily to cool down").foregroundStyle(.teal) }
        let rest = CooldownSectionRules.compactText(hero: heroValue, distance: isOffer ? nil : snapshot.distanceMeters)
        return minimalTitle.foregroundStyle(.teal) + Text(verbatim: rest)
    }

    private var minimalTitle: Text {
        if case .offer(.workoutComplete, _, _, _, _) = model.cooldown { return Text("Workout complete") }
        return isOffer ? Text("Target reached") : Text("Cooldown")
    }

    /// The identifier of the cooldown: `cooldown.waiting` before the first stroke, `cooldown.active`
    /// once it runs (the offer's sits on its status line).
    private struct ActiveIdentifier: ViewModifier {
        let isActive: Bool
        var isWaiting = false
        func body(content: Content) -> some View {
            if isActive {
                content.accessibilityElement(children: .combine)
                    .accessibilityIdentifier(isWaiting ? "cooldown.waiting" : "cooldown.active")
            } else {
                content
            }
        }
    }

    /// The offer's identifier on the one-row layout.
    private struct OfferIdentifier: ViewModifier {
        let isOffer: Bool
        func body(content: Content) -> some View {
            if isOffer { content.accessibilityIdentifier("cooldown.offer") } else { content }
        }
    }

    // MARK: Rails (iPhone landscape, short windows)

    private func railsLayout(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            leftRail.railPanel(edges: [.leading, .vertical])
            railsCentre
                .padding(.horizontal, LiveView.railCentreMargin)
            if showsLevel {
                rightRail.railPanel(edges: [.trailing, .vertical])
            }
        }
    }

    private var leftRail: some View {
        VStack(spacing: LiveView.railGap) {
            if isOffer {
                finishButton()
                coolDownButton(fills: true, rail: true)
            } else {
                finishButton(fills: true)
            }
        }
        .frame(width: LiveView.railWidth)
    }

    private var rightRail: some View {
        VStack(spacing: LiveView.railGap) {
            levelButton(up: true)
            levelValue(size: 44, caption: levelCaption)
            levelButton(up: false)
        }
        .frame(width: LiveView.railWidth)
    }

    private var railsCentre: some View {
        let shown = isOffer ? [values[0], values[2]] : values
        return VStack(spacing: 8) {
            Spacer(minLength: 0)
            header(titleFont: .title3, heroSize: 80, spacing: 2)
                .modifier(ActiveIdentifier(isActive: !isOffer, isWaiting: isWaiting))
            valueGrid(shown, columns: isOffer ? 2 : 4, size: 28)
            hint
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    // MARK: Full (iPad, Mac)

    private func fullLayout(size: CGSize) -> some View {
        ViewThatFits(in: .vertical) {
            fullContent(size: size, heroSize: 160)
            fullContent(size: size, heroSize: 120)
            fullContent(size: size, heroSize: 80)
            railsLayout(width: size.width)
        }
    }

    private func fullContent(size: CGSize, heroSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)
            header(titleFont: .largeTitle, heroSize: heroSize, spacing: 6)
                .modifier(ActiveIdentifier(isActive: !isOffer, isWaiting: isWaiting))
            Spacer(minLength: 16)
            valueGrid(values, columns: isOffer || size.width >= 600 ? values.count : 2, size: 44)
                .frame(maxWidth: 900)
            Spacer(minLength: 16)
            hint
            Spacer(minLength: 16)
            fullControls(width: size.width)
        }
        .padding()
    }

    @ViewBuilder private func fullControls(width: CGFloat) -> some View {
        if LiveView.fullControls(width: width, motorised: showsLevel) == .oneRow {
            HStack(spacing: LiveView.railGap) {
                if showsLevel { levelRow(caption: levelCaption, fills: false) }
                Spacer(minLength: 0)
                if isOffer {
                    finishButton().frame(width: LiveView.fullEndWidth)
                    coolDownButton().frame(minWidth: LiveView.fullMainMinWidth, maxWidth: 260)
                } else {
                    finishButton().frame(minWidth: LiveView.fullMainMinWidth, maxWidth: 260)
                }
            }
            .frame(height: LiveView.rowingControl)
        } else {
            VStack(spacing: LiveView.railGap) {
                if showsLevel { levelRow(caption: levelCaption, fills: true) }
                buttonRow(finishWidth: LiveView.compactEndWidth)
            }
        }
    }
}

#if DEBUG
#Preview("Target reached") { CooldownView(model: Fixtures.cooldownOffer()) }
#Preview("Workout complete") {
    CooldownView(model: Fixtures.cooldownOffer(target: .intervals(Fixtures.timedIntervals)))
}
#Preview("Target reached, time target") { CooldownView(model: Fixtures.cooldownOffer(target: .time(seconds: 600))) }
#Preview("Target reached, manual") { CooldownView(model: Fixtures.cooldownOffer(kind: .manual)) }
#Preview("Target reached, compact") { CooldownView(model: Fixtures.cooldownOffer()).frame(width: 320, height: 480) }
#Preview("Target reached, landscape") { CooldownView(model: Fixtures.cooldownOffer()).frame(width: 750, height: 381) }
#Preview("Cooldown waiting") { CooldownView(model: Fixtures.cooldownActive(waiting: true)) }
#Preview("Cooldown") { CooldownView(model: Fixtures.cooldownActive()) }
#Preview("Cooldown, compact") { CooldownView(model: Fixtures.cooldownActive()).frame(width: 320, height: 480) }
#Preview("Cooldown, landscape") { CooldownView(model: Fixtures.cooldownActive()).frame(width: 750, height: 381) }
#endif
