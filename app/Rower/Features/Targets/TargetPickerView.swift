import RowerKit
import SwiftUI

/// Kind of target, as chosen with the segmented picker (UC-06 AC1).
enum TargetKind: String, CaseIterable, Identifiable {
    case time, distance, calories, strokes
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .time: "Time"
        case .distance: "Distance"
        case .calories: "Calories"
        case .strokes: "Strokes"
        }
    }

    /// One-tap presets (UC-06 AC1); demo mode adds 1 min and 100 m for quick tries.
    func presets(demo: Bool = false) -> [SessionTarget] {
        switch self {
        case .time: (demo ? [SessionTarget.time(seconds: 60)] : [])
            + [5, 10, 15, 20, 25, 30, 45, 60].map { .time(seconds: $0 * 60) }
        case .distance: ((demo ? [100] : []) + [500, 1_000, 1_500, 2_000, 2_500, 3_000, 4_000, 5_000, 6_000, 10_000])
            .map { .distance(meters: $0) }
        case .calories: [25, 50, 75, 100, 150, 200, 250, 300].map { .calories($0) }
        // 5 m per stroke: the same as 500 m to 10 km.
        case .strokes: [100, 200, 300, 400, 500, 600, 800, 1_000, 1_200, 2_000].map { .strokes($0) }
        }
    }

    /// Allowed custom values (UC-06 AC1); time is in seconds.
    var range: ClosedRange<Int> {
        switch self {
        case .time: 60...(180 * 60 + 55)
        case .distance: 100...100_000
        case .calories: 1...5_000
        case .strokes: 1...10_000
        }
    }

    /// Kind of a picker target; `nil` for interval workouts, which have their own sheet.
    static func kind(of target: SessionTarget) -> TargetKind? {
        switch target {
        case .time: .time
        case .distance: .distance
        case .calories: .calories
        case .strokes: .strokes
        case .intervals, .program: nil
        }
    }

    /// Custom target for a typed or picked value, clamped to `range`.
    func target(value: Int) -> SessionTarget {
        let value = min(max(value, range.lowerBound), range.upperBound)
        switch self {
        case .time: return .time(seconds: value)
        case .distance: return .distance(meters: value)
        case .calories: return .calories(value)
        case .strokes: return .strokes(value)
        }
    }
}

/// Opponent of a race (UC-14 AC3); the picker always starts with `.none`.
enum Opponent: String, CaseIterable, Identifiable {
    case none, personalBest, earlierWorkout, fixedPace
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .none: "Solo"
        case .personalBest: "Personal best"
        case .earlierWorkout: "Earlier workout"
        case .fixedPace: "Steady pace"
        }
    }
}

/// What the user chose to race against; `reference` is resolved to samples by `RootView`.
enum GhostChoice: Equatable {
    case reference(WorkoutSummary)
    case fixedPace(Int)
}

/// Rules of the opponent choice (UC-14 AC3, Decisions 20 and 21).
enum OpponentRules {
    /// Fixed pace range (seconds per 500 m) and the first value.
    static let paceRange = 60...300
    static let defaultPace = 150
    /// Rows of "Earlier workout" are capped.
    static let maxEarlierRows = 50

    /// "Personal best" and "Earlier workout" appear only when a reference exists.
    static func available(references: [WorkoutSummary]) -> [Opponent] {
        GhostReferences.candidates(references).isEmpty ? [.none, .fixedPace] : Opponent.allCases
    }

    /// With an opponent only time and distance targets can be chosen.
    static func kinds(for opponent: Opponent) -> [TargetKind] {
        opponent == .none ? TargetKind.allCases : [.time, .distance]
    }

    static func recents(_ recents: [SessionTarget], for opponent: Opponent) -> [SessionTarget] {
        recents.filter { target in TargetKind.kind(of: target).map { kinds(for: opponent).contains($0) } ?? false }
    }

    /// The remembered pace, clamped; the first value without one.
    static func pace(stored: Int?) -> Int {
        guard let stored else { return defaultPace }
        return min(max(stored, paceRange.lowerBound), paceRange.upperBound)
    }

    /// Pace from the minutes and seconds pickers, clamped to the range.
    static func pace(minutes: Int, seconds: Int) -> Int {
        min(max(minutes * 60 + seconds, paceRange.lowerBound), paceRange.upperBound)
    }

    /// Start guards after the reference samples were decoded (Decision 21): no session or
    /// summary yet, the rower still connected, demo mode unchanged since the choice.
    static func shouldStart(sessionActive: Bool, connected: Bool, isDemo: Bool, wasDemo: Bool) -> Bool {
        !sessionActive && connected && isDemo == wasDemo
    }
}

/// Target picker content (UC-06 AC1/AC4, UC-14 AC3). Solo and Steady pace are "choose, then Start":
/// grouped sections Opponent (with the pace for Steady pace), Recent and New target (type control,
/// presets, custom value at the end) scroll; a summary of what starts and the one Start button are
/// pinned at the bottom. Wide but short sheets (iPhone landscape) use two columns. Personal best and
/// Earlier workout work the same way (I-29): their tiles and rows select, Start starts the race.
/// The sheet chrome is `TargetPickerSheet`.
struct TargetPickerView: View {
    @Environment(\.calorieSource) private var calorieSource
    /// Recent targets; "Remove from Recent" takes one out at once (I-22).
    @State private var recents: [SessionTarget]
    /// Demo mode adds the 1 min and 100 m presets.
    var isDemo = false
    /// `GhostReferences.candidates` of the saved (or demo) workouts, filtered once in `init`
    /// rather than per render (typing a custom value re-renders the view).
    private let candidates: [WorkoutSummary]
    /// `GhostReferences.bests` and the available opponents of `candidates`, also computed once.
    private let bests: [(key: BestKey, best: WorkoutSummary)]
    private let opponents: [Opponent]
    /// Dominant level per reference id, for the second line of tiles and the date line of rows.
    private let levels: [UUID: Int]
    var onSelect: (SessionTarget, GhostChoice?) -> Void = { _, _ in }
    var onRemoveRecent: (SessionTarget) -> Void = { _ in }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var kind: TargetKind
    @State private var opponent: Opponent
    @State private var pace: Int
    @State private var selection: PickerSelection?
    @State private var minutes = 20
    @State private var seconds = 0
    /// Typed custom value. A `String` binding updates while typing; a `TextField(value:format:)`
    /// would only update on Return, which the number pad does not have.
    @State private var customText: String
    @FocusState private var customFocused: Bool
    /// The last two-column decision, kept while the custom value has focus (I-23).
    @State private var twoColumnsDecision: Bool?

    /// NFR-22: gap between adjacent tap targets, main action height.
    private let gap: CGFloat = 20
    private let startHeight: CGFloat = 77
    /// Vertical padding a `.bordered` button adds around its label on iOS; label heights subtract it
    /// so the buttons come out at the sizes above.
    private let borderedPadding: CGFloat = 14
    /// Margin of the sections and padding inside them: 10 + 10 per side leaves 80 pt tiles at 320 pt.
    private let margin: CGFloat = 10

    init(recents: [SessionTarget] = [], references: [WorkoutSummary] = [], levels: [UUID: Int] = [:], isDemo: Bool = false,
         fixedPace: Int = OpponentRules.defaultPace, initialKind: TargetKind = .distance, initialOpponent: Opponent = .none, initialCustomText: String = "",
         initialReference: UUID? = nil,
         onSelect: @escaping (SessionTarget, GhostChoice?) -> Void = { _, _ in },
         onRemoveRecent: @escaping (SessionTarget) -> Void = { _ in }) {
        _recents = State(initialValue: recents)
        self.onRemoveRecent = onRemoveRecent
        self.isDemo = isDemo
        let candidates = GhostReferences.candidates(references)
        self.candidates = candidates
        bests = GhostReferences.bests(in: candidates, levels: levels)
        opponents = OpponentRules.available(references: candidates)
        self.levels = levels
        self.onSelect = onSelect
        _kind = State(initialValue: OpponentRules.kinds(for: initialOpponent).contains(initialKind) ? initialKind : .distance)
        _opponent = State(initialValue: initialOpponent)
        _pace = State(initialValue: OpponentRules.pace(stored: fixedPace))
        _customText = State(initialValue: initialCustomText)
        _selection = State(initialValue: initialReference.map { .reference($0) } ?? (initialCustomText.isEmpty
                           ? TargetPickerRules.initialSelection(recents: recents, opponent: initialOpponent) : .custom))
    }

    var body: some View {
        GeometryReader { geometry in
            let proposed = TargetPickerLayout.twoColumns(width: geometry.size.width, height: geometry.size.height)
            let twoColumns = TargetPickerLayout.decision(previous: twoColumnsDecision, proposed: proposed,
                                                         customFocused: customFocused)
            let columns = TargetPickerLayout.columns(width: geometry.size.width, twoColumns: twoColumns,
                                                     accessibilitySize: dynamicTypeSize.isAccessibilitySize)
            content(twoColumns: twoColumns, columns: columns)
                .onChange(of: twoColumns, initial: true) { twoColumnsDecision = twoColumns }
        }
        .background(Self.groupedBackground)
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .onChange(of: opponent) {
            selection = TargetPickerRules.selectionAfter(selection, opponent: opponent, kind: kind)
            if !OpponentRules.kinds(for: opponent).contains(kind) { kind = .distance }
        }
        .onChange(of: kind) { customText = "" }
        .onChange(of: customText) { updateCustomSelection() }
        .onChange(of: customFocused) { updateCustomSelection() }
    }

    @ViewBuilder private func content(twoColumns: Bool, columns: Int) -> some View {
        if twoColumns {
            // Short height (iPhone landscape): opponent with summary and Start on the left,
            // the targets on the right, so Start never sits below the fold.
            HStack(spacing: 0) {
                column { opponentSection }
                    .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
                Divider()
                column { targetSections(columns: columns) }
            }
        } else {
            column {
                opponentSection
                targetSections(columns: columns)
            }
            // Summary and Start pinned above the home indicator and the keyboard.
            .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
        }
    }

    /// What the opponent chooses from: targets (Solo, Steady pace), personal bests or earlier workouts.
    @ViewBuilder private func targetSections(columns: Int) -> some View {
        switch opponent {
        case .none, .fixedPace:
            recentSection(columns: columns)
            newTargetSection(columns: columns)
        case .personalBest:
            personalBests(columns: columns)
        case .earlierWorkout:
            earlierWorkouts
        }
    }

    /// One scrolling column of sections, limited to a readable width on wide sheets.
    private func column(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: gap) { content() }
                .padding(.horizontal, margin)
                .padding(.vertical, 16)
                .frame(maxWidth: TargetPickerLayout.columnWidth)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// A grouped section: a small header above a card (system grouped style).
    private func section(_ title: LocalizedStringKey, spacing: CGFloat = 12,
                         @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionHeader(title)
            VStack(alignment: .leading, spacing: spacing) { content() }
                .padding(margin)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    /// Header of a grouped section (footnote, secondary, upper case as in a grouped list).
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, margin)
            .accessibilityAddTraits(.isHeader)
    }

    private func updateCustomSelection() {
        selection = TargetPickerRules.selectionAfterCustomEdit(selection, text: customText, focused: customFocused)
    }

    private var choice: GhostChoice? {
        if isReferenceOpponent { return selectedReference.map { .reference($0) } }
        return opponent == .fixedPace ? .fixedPace(pace) : nil
    }

    private var isReferenceOpponent: Bool { opponent == .personalBest || opponent == .earlierWorkout }

    private var selectedReference: WorkoutSummary? {
        TargetPickerRules.reference(for: selection, in: candidates)
    }

    private var startTarget: SessionTarget? {
        if isReferenceOpponent { return selectedReference.map(TargetPickerRules.target(of:)) }
        return TargetPickerRules.startTarget(selection: selection, kind: kind, customText: customText, minutes: minutes, seconds: seconds)
    }

    private func removeRecent(_ target: SessionTarget) {
        recents.removeAll { $0 == target }
        selection = TargetPickerRules.selectionAfter(removing: target, from: selection)
        onRemoveRecent(target)
    }

    private func select(_ target: SessionTarget) {
        let tapped = TargetPickerRules.tap(target)
        selection = tapped.selection
        customText = tapped.customText
        customFocused = false
    }

    // MARK: - Opponent

    private var opponentSection: some View {
        // The header names the section; the menu shows the chosen opponent (no second "Opponent" label).
        section("Opponent") {
            opponentMenu
            if opponent == .fixedPace {
                Divider()
                // The pace belongs to the opponent: indented below it.
                paceSection.padding(.leading, margin)
            }
        }
    }

    private var opponentMenu: some View {
        Menu {
            Picker(selection: $opponent) {
                ForEach(opponents) { Text($0.title).tag($0) }
            } label: {
                Text("Opponent")
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text(opponent.title)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).accessibilityHidden(true)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44 - borderedPadding)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.bordered)
        #if os(macOS)
        .menuStyle(.button)
        #endif
        .accessibilityLabel(Text("Opponent"))
        .accessibilityValue(Text(opponent.title))
        .accessibilityIdentifier("picker.opponent")
    }

    /// Fixed pace: the title with the minutes and seconds menus in one row (the menus show the value).
    private var paceSection: some View {
        // Narrow sheets (320 pt): the title above the menus, so the values are not squeezed to "2…".
        ViewThatFits(in: .horizontal) {
            HStack(spacing: gap) {
                Text("Pace per 500 m").lineLimit(1)
                paceMenus
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Pace per 500 m")
                paceMenus
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("picker.pace")
    }

    private var paceMenus: some View {
        HStack(spacing: gap) {
            valueMenu("Minutes", selection: paceMinutes, values: Array(1...5)) { Text("\($0) min") }
            valueMenu("Seconds", selection: paceSeconds, values: Array(0...59)) { Text("\($0) s") }
        }
    }

    private var paceMinutes: Binding<Int> {
        Binding { pace / 60 } set: { pace = OpponentRules.pace(minutes: $0, seconds: pace % 60) }
    }

    private var paceSeconds: Binding<Int> {
        Binding { pace >= 300 ? 0 : pace % 60 } set: { pace = OpponentRules.pace(minutes: pace / 60, seconds: $0) }
    }

    // MARK: - Targets (Solo, Steady pace)

    /// The "Recent" section: only when recent targets exist for the opponent.
    @ViewBuilder private func recentSection(columns: Int) -> some View {
        let items = TargetPickerLayout.recentItems(recents: recents, opponent: opponent)
        if !items.isEmpty {
            section("Recent") { tileGrid(items, columns: columns, removable: true) }
        }
    }

    /// Type control, presets and, as the last choice, the custom value.
    private func newTargetSection(columns: Int) -> some View {
        // NFR-22: 20 pt between the type control, the tiles and the custom value (all tap targets).
        section("New target", spacing: gap) {
            kindPicker
            tileGrid(TargetPickerLayout.presetItems(kind: kind, isDemo: isDemo), columns: columns)
            customValue
        }
    }

    /// The segmented type control; at accessibility text sizes (and so for long translations the
    /// segments cannot hold) a menu row "Target type" with the current type (UC-06 AC4). A segmented
    /// control shrinks its text instead of reporting that it does not fit, so `ViewThatFits` cannot decide.
    @ViewBuilder private var kindPicker: some View {
        if TargetPickerLayout.typeControlAsMenu(accessibilitySize: dynamicTypeSize.isAccessibilitySize) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Target type").font(.subheadline.bold())
                kindMenu
            }
        } else {
            Picker("Target type", selection: $kind) {
                ForEach(OpponentRules.kinds(for: opponent)) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.extraLarge)
        }
    }

    private var kindMenu: some View {
        Menu {
            Picker(selection: $kind) {
                ForEach(OpponentRules.kinds(for: opponent)) { Text($0.title).tag($0) }
            } label: {
                Text("Target type")
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Text(kind.title)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).accessibilityHidden(true)
            }
            .font(.headline)
            .frame(minHeight: 44 - borderedPadding)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.bordered)
        #if os(macOS)
        .menuStyle(.button)
        #endif
        .accessibilityLabel(Text("Target type"))
        .accessibilityValue(Text(kind.title))
        .accessibilityIdentifier("picker.kindMenu")
    }

    private func tileGrid(_ targets: [SessionTarget], columns: Int, removable: Bool = false) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
            ForEach(targets, id: \.self) { target in
                TargetTile(target: target, selected: selection == .tile(target),
                           onRemove: removable ? { removeRecent(target) } : nil) { select(target) }
            }
        }
    }

    // MARK: - Custom value

    /// The custom value with its range; editing it selects it (UC-06 AC4).
    private var customValue: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Custom value").font(.subheadline.bold())
                Spacer(minLength: 0)
                if kind != .time { Text(Self.rangeHint(kind, calorieSource: calorieSource)).font(.footnote).foregroundStyle(.secondary) }
            }
            if kind == .time {
                HStack(spacing: gap) {
                    valueMenu("Minutes", selection: customBinding($minutes), values: Array(1...180),
                              height: TargetTile.height, selected: selection == .custom) { Text("\($0) min") }
                    valueMenu("Seconds", selection: customBinding($seconds), values: Array(stride(from: 0, through: 55, by: 5)),
                              height: TargetTile.height, selected: selection == .custom) { Text("\($0) s") }
                }
            } else {
                TextField(text: $customText, prompt: Text("Value")) {
                    Text("Value")
                }
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .textFieldStyle(.plain)
                .focused($customFocused)
                .font(.title2.monospacedDigit())
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: TargetTile.height)
                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: TargetTile.cornerRadius))
                .overlay { selectionBorder(selection == .custom) }
                .accessibilityIdentifier("picker.customValue")
            }
        }
    }

    /// A time menu binding that also selects the custom value, even when the same value is picked again.
    private func customBinding(_ value: Binding<Int>) -> Binding<Int> {
        Binding { value.wrappedValue } set: {
            value.wrappedValue = $0
            selection = .custom
        }
    }

    private func selectionBorder(_ selected: Bool) -> some View {
        RoundedRectangle(cornerRadius: TargetTile.cornerRadius).strokeBorder(.tint, lineWidth: 2).opacity(selected ? 1 : 0)
    }

    // MARK: - Start

    /// What starts and the one prominent Start button, pinned at the bottom with its own background.
    private var startBar: some View {
        let target = startTarget
        return VStack(spacing: 8) {
            Text(verbatim: isReferenceOpponent
                 ? TargetPickerRules.referenceSummary(opponent: opponent, reference: selectedReference,
                                                      level: selectedReference.flatMap { levels[$0.id] })
                 : TargetPickerRules.summary(target: target, choice: choice, calorieSource: calorieSource))
                .font(.subheadline.bold())
                .foregroundStyle(target == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("picker.summary")
            Button {
                if let target { onSelect(target, choice) }
            } label: {
                Text("Start").font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: startHeight - borderedPadding)
            }
            .buttonStyle(.borderedProminent)
            .disabled(target == nil)
            .accessibilityIdentifier("picker.start")
        }
        .padding(.horizontal, 2 * margin)
        .padding(.vertical, 10)
        .frame(maxWidth: TargetPickerLayout.columnWidth)
        .frame(maxWidth: .infinity)
        // Opaque, so scrolled tiles end cleanly at the divider instead of showing through.
        .background(Self.groupedBackground)
        .overlay(alignment: .top) { VStack { Divider() } } // VStack: horizontal also inside the two-column HStack
    }

    /// A value chosen from a menu, as a large bordered button showing the current value.
    private func valueMenu(_ title: LocalizedStringKey, selection: Binding<Int>, values: [Int], height: CGFloat = 44,
                           selected: Bool = false, text: @escaping (Int) -> Text) -> some View {
        Menu {
            Picker(selection: selection) {
                ForEach(values, id: \.self) { text($0).tag($0) }
            } label: {
                Text(title)
            }
            .pickerStyle(.inline)
        } label: {
            text(selection.wrappedValue)
                .font(.title3.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: height - borderedPadding)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: TargetTile.cornerRadius))
        #if os(macOS)
        .menuStyle(.button)
        #endif
        .overlay { selectionBorder(selected) }
        .accessibilityLabel(Text(title))
        .accessibilityValue(text(selection.wrappedValue))
    }

    // MARK: - Colours

    /// System grouped style: grey background, sections as cards on it.
    #if os(iOS)
    static let groupedBackground = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    #else
    static let groupedBackground = Color(nsColor: .windowBackgroundColor)
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
    #endif

    // MARK: - Opponents with a reference

    /// Personal bests as tiles in the grid of the presets, grouped by target type (I-29).
    private func personalBests(columns: Int) -> some View {
        ForEach(TargetPickerRules.sections(of: bests), id: \.kind) { section in
            self.section(section.kind.title) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
                    ForEach(section.entries, id: \.best.id) { entry in
                        PersonalBestTile(best: entry.best, level: entry.key.level,
                                         selected: selection == .reference(entry.best.id)) { selectReference(entry.best) }
                    }
                }
            }
        }
    }

    /// Earlier workouts as rows, newest first: date and level above the target on the left, the result right.
    private var earlierWorkouts: some View {
        // Rows directly in the card, separated by dividers, like a grouped list (one level, no tiles).
        section("Earlier workout", spacing: 4) {
            let rows = Array(candidates.prefix(OpponentRules.maxEarlierRows))
            ForEach(rows, id: \.id) { workout in
                if workout.id != rows.first?.id { Divider().padding(.leading, 12) }
                EarlierWorkoutRow(workout: workout, level: levels[workout.id],
                                  selected: selection == .reference(workout.id)) { selectReference(workout) }
            }
        }
    }

    private func selectReference(_ workout: WorkoutSummary) {
        selection = .reference(workout.id)
    }

    // MARK: - Text

    static func label(_ target: SessionTarget, calorieSource: CalorieSource = .console) -> Text {
        switch target {
        case .time(let seconds): Text(verbatim: LiveMetric.formatTime(.seconds(seconds)))
        case .distance(let meters): Text("\(LiveMetric.formatCount(meters)) m")
        case .calories(let kcal):
            calorieSource == .estimate
                ? Text(verbatim: CalorieText.amountText(kcal, isEstimate: true))
                : Text("\(LiveMetric.formatCount(kcal)) kcal")
        case .strokes(let count): Text("\(LiveMetric.formatCount(count)) strokes")
        case .intervals(let workout): IntervalFormat.label(workout)
        case .program(let run): IntervalFormat.label(run)
        }
    }

    static func rangeHint(_ kind: TargetKind, calorieSource: CalorieSource = .console) -> LocalizedStringKey {
        let low = LiveMetric.formatCount(kind.range.lowerBound), high = LiveMetric.formatCount(kind.range.upperBound)
        switch kind {
        case .distance: return "\(low)–\(high) m"
        case .calories: return calorieSource == .estimate ? "\(low)–\(high) kcal (est.)" : "\(low)–\(high) kcal"
        default: return "\(low)–\(high) strokes"
        }
    }
}

/// Sheet chrome (own navigation stack, title, Cancel) around `TargetPickerView`.
struct TargetPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var recents: [SessionTarget]
    var references: [WorkoutSummary] = []
    /// Dominant level per reference id (UC-14 AC3); the sheet passes no references until it is loaded.
    var levels: [UUID: Int] = [:]
    var isDemo = false
    var fixedPace: Int = OpponentRules.defaultPace
    var onSelect: (SessionTarget, GhostChoice?) -> Void
    var onRemoveRecent: (SessionTarget) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            TargetPickerView(recents: recents, references: references, levels: levels, isDemo: isDemo, fixedPace: fixedPace,
                             onSelect: { target, choice in
                dismiss()
                onSelect(target, choice)
            }, onRemoveRecent: onRemoveRecent)
            .navigationTitle(Text("Row with a target"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 360, idealWidth: 600, minHeight: 480, idealHeight: 680)
        #endif
    }
}

#if DEBUG
#Preview("Target picker: solo") { TargetPickerView(recents: Fixtures.recentTargets) }
#Preview("Target picker: solo, no recents") { TargetPickerView() }
#Preview("Target picker: time with recents") { TargetPickerView(recents: Fixtures.recentTargets, initialKind: .time) }
#Preview("Target picker: steady pace") {
    TargetPickerView(recents: Fixtures.recentTargets, fixedPace: 135, initialOpponent: .fixedPace)
}
#Preview("Target picker: custom typed") {
    TargetPickerView(recents: Fixtures.recentTargets, initialCustomText: "1750")
}
#Preview("Target picker: strokes, 320 pt") {
    TargetPickerView(recents: Fixtures.recentTargets, initialKind: .strokes).frame(width: 320, height: 640)
}
#Preview("Target picker: iPad form sheet") {
    TargetPickerView(recents: Fixtures.recentTargets).frame(width: 580, height: 600)
}
#Preview("Target picker: personal best") {
    TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                     initialOpponent: .personalBest)
}
#Preview("Target picker: earlier workout") {
    TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                     initialOpponent: .earlierWorkout)
}
#Preview("Target picker: personal best selected") {
    TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                     initialOpponent: .personalBest, initialReference: Fixtures.pickerBestID())
}
#Preview("Target picker: personal best, landscape") {
    TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                     initialOpponent: .personalBest).frame(width: 750, height: 320)
}
#Preview("Target picker: earlier workout, landscape") {
    TargetPickerView(references: Fixtures.statisticsSummaries(), levels: Fixtures.statisticsLevels(),
                     initialOpponent: .earlierWorkout).frame(width: 750, height: 320)
}
#Preview("Target picker: landscape") {
    TargetPickerView(recents: Fixtures.recentTargets, references: Fixtures.statisticsSummaries()).frame(width: 750, height: 320)
}
#Preview("Target picker: landscape, steady pace") {
    TargetPickerView(recents: Fixtures.recentTargets, fixedPace: 135, initialOpponent: .fixedPace).frame(width: 750, height: 320)
}
#Preview("Target picker: type menu") {
    TargetPickerView(recents: Fixtures.recentTargets).environment(\.dynamicTypeSize, .accessibility3)
}
#Preview("Target picker sheet") { TargetPickerSheet(recents: Fixtures.recentTargets) { _, _ in } }
#Preview("Target picker: calories on the estimate") {
    TargetPickerView(recents: Fixtures.recentTargets + [.calories(150)], initialKind: .calories)
        .environment(\.calorieSource, .estimate)
}
#endif
