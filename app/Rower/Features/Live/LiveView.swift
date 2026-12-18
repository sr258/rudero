import RowerKit
import SwiftUI

/// The live screen (UC-09). Fixed font sizes: NFR-09 exempts it from system text styles.
/// Draws its own top row because gallery states have no navigation bar.
struct LiveView: View {
    let model: LiveModel

    @State private var showDisplay = false
    /// Secondary slots of the layout on screen (0 full, 2 rails, 3 compact); the display sheet
    /// shows that many slot pickers. Set when a layout appears, so it follows the one chosen.
    @State private var displaySlots = 0
    #if os(iOS)
    @Environment(PiPController.self) private var pip: PiPController?
    @AppStorage(PiPPlayback.autoStartKey) private var pipAutoStart = true
    @AppStorage(PiPFormat.key) private var pipFormatRaw = PiPFormat.standard.rawValue
    #endif

    private let controlSize: CGFloat = 60
    /// Glyph frame of the level buttons of the small fallback (frames too short for 96 pt controls,
    /// such as 320 x 480); the bordered style adds its padding, so the visible button is about
    /// 60 x 60 pt (Decision 21) and the bottom row still fits 320 pt.
    private let compactGlyph = CGSize(width: 36, height: 48)

    var body: some View {
        // One GeometryReader at the root: crossing a size threshold swaps the layout
        // but keeps the identity of the screen (no state is recreated).
        GeometryReader { geometry in
            switch Self.layout(for: geometry.size) {
            case .compact:
                compactLayout(width: geometry.size.width)
            case .rails:
                railsLayout(width: geometry.size.width)
            case .full:
                fullLayout(size: geometry.size)
            }
        }
        // On the root, not on the button: crossing the width threshold must not dismiss it.
        .sheet(isPresented: $showDisplay) {
            LiveDisplaySettingsSheet(settings: displaySettings)
        }
    }

    /// Width below which the single-column layout is used (UC-26).
    static let compactThreshold: CGFloat = 500
    /// Height below which a wide screen uses the control rails (landscape iPhone, short window).
    static let railsHeightThreshold: CGFloat = 500

    enum Layout: Equatable { case compact, rails, full }

    /// The layout for the available size (NFR-23: none of them scrolls).
    static func layout(for size: CGSize) -> Layout {
        if size.width < compactThreshold { return .compact }
        if size.height < railsHeightThreshold { return .rails }
        return .full
    }

    private func fullLayout(size: CGSize) -> some View {
        // The largest main value and metrics that fit (a tall iPad gets bigger numbers instead of an
        // empty band, NFR-21); the interval and program rows (S06) are taller than the plain target
        // row. When even the reduced main value does not fit (a short, wide window), the rails
        // layout, whose rowing controls stay 15 mm as well (NFR-22, NFR-23).
        let controls = Self.fullControls(width: size.width, motorised: model.kind == .motorised)
        return ViewThatFits(in: .vertical) {
            fullContent(width: size.width, hero: .largeHero, grid: .largeGrid, controls: controls).onAppear { displaySlots = 0 }
            fullContent(width: size.width, hero: .hero, grid: .grid, controls: controls).onAppear { displaySlots = 0 }
            fullContent(width: size.width, hero: .reducedHero, grid: .grid, controls: controls).onAppear { displaySlots = 0 }
            // Half an iPad 6 in landscape (507 x 748) with an interval or program row: three
            // metric columns save a row, and End moves to the top row to save the second control row.
            fullContent(width: size.width, hero: .reducedHero, grid: .grid, columns: 3, controls: controls)
                .onAppear { displaySlots = 0 }
            fullContent(width: size.width, hero: .reducedHero, grid: .grid, columns: 3, controls: .endOnTop)
                .onAppear { displaySlots = 0 }
            railsLayout(width: size.width)
        }
    }

    /// Where the full layout puts its session controls (NFR-07, NFR-22): all 15 mm and alike.
    enum FullControls: Equatable {
        /// Level − value + on the left, End and Pause on the right, in one row at the bottom.
        case oneRow
        /// Level row, then End beside Pause (narrow full widths, like the compact layout).
        case twoRows
        /// Level and Pause at the bottom, End in the top row (last resort for short frames).
        case endOnTop
    }

    /// Width of End and the minimum width of the main button in the full layout's control row.
    static let fullEndWidth: CGFloat = 140
    static let fullMainMinWidth: CGFloat = 160

    /// One control row when level, End and Pause fit side by side with 20 pt gaps; else two rows.
    static func fullControls(width: CGFloat, motorised: Bool) -> FullControls {
        let level = motorised ? 2 * rowingControl + 60 + 3 * railGap : 0
        let needed = level + fullEndWidth + railGap + fullMainMinWidth + railGap
        return width - 32 >= needed ? .oneRow : .twoRows
    }

    /// Level − value + left, End and the main button right, all 96 pt high, 20 pt apart.
    private func fullControlRow(includesEnd: Bool) -> some View {
        HStack(spacing: Self.railGap) {
            if model.kind == .motorised {
                levelButton(up: false).frame(width: Self.rowingControl)
                levelValue(size: 44).frame(minWidth: 60)
                levelButton(up: true).frame(width: Self.rowingControl)
            }
            Spacer(minLength: 0)
            if includesEnd {
                leadingButton
                    .font(.title3.bold())
                    .buttonStyle(RailButtonStyle(prominent: false, minHeight: Self.rowingControl))
                    .frame(width: Self.fullEndWidth)
            }
            rowingMainButton(stacked: false)
                .frame(minWidth: Self.fullMainMinWidth, maxWidth: 260)
        }
        .frame(height: Self.rowingControl)
    }

    /// End, level and main buttons of 15 mm (NFR-07, NFR-22). The free height is shared between the
    /// gaps around the main value and the metrics; the target bar sits below the main value (S09c Decision 18).
    private func fullContent(width: CGFloat, hero: MetricTile.Style, grid gridStyle: MetricTile.Style,
                             columns: Int? = nil, controls: FullControls) -> some View {
        VStack(spacing: 0) {
            topRow(compact: false, leading: controls == .endOnTop ? .rowing : .none,
                   balanced: Self.balancedTopRow(width: width))
            if model.connectionLost { banner.padding(.top, 16) }
            Spacer(minLength: 16)
            MetricTile(metric: model.hero, model: model, style: hero)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 16)
            if model.snapshot.target != nil {
                targetRow(compact: false)
                Spacer(minLength: 16)
            }
            grid(columns: columns ?? (width >= 700 ? 3 : 2), style: gridStyle)
            Spacer(minLength: 16)
            switch controls {
            case .oneRow: fullControlRow(includesEnd: true)
            case .twoRows: compactRowingControls
            case .endOnTop: fullControlRow(includesEnd: false)
            }
        }
        .padding()
    }

    /// Single column that never scrolls (UC-26 AC1-3, NFR-23). Rowing controls of 15 mm (NFR-07,
    /// NFR-22) whenever they fit, otherwise (320 x 480, a short Mac window) the 60 pt row.
    private func compactLayout(width: CGFloat) -> some View {
        ViewThatFits(in: .vertical) {
            compactContent(hero: .compactHero, controls: .rowing, width: width)
            compactContent(hero: .compactReducedHero, controls: .rowing, width: width)
            compactContent(hero: .compactHero, controls: .small, width: width)
        }
        .onAppear { displaySlots = 3 }
    }

    /// Size of the session controls of the compact layout.
    enum CompactControls: Equatable {
        /// End, Pause and level − / + of 15 mm in a block at the bottom (NFR-22).
        case rowing
        /// End in the top row, level and Pause in one 60 pt row (fallback for tiny frames).
        case small
    }

    /// Width of the End button beside the main button in the compact rowing block.
    static let compactEndWidth: CGFloat = 112
    /// Width the compact level row needs with a level value of `valueWidth`.
    static func compactLevelRowWidth(valueWidth: CGFloat) -> CGFloat {
        2 * rowingControl + 2 * railGap + valueWidth
    }

    private func compactContent(hero: MetricTile.Style, controls: CompactControls, width: CGFloat) -> some View {
        // Spacers with minimum lengths spread the content over the height (Decision 26).
        VStack(spacing: 0) {
            topRow(compact: true, leading: controls == .rowing ? .none : .regular,
                   balanced: Self.balancedTopRow(width: width))
            if model.connectionLost { banner.padding(.top, 8) }
            Spacer(minLength: 4)
            MetricTile(metric: model.hero, model: model, style: hero)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 8)
            if model.snapshot.target != nil {
                targetRow(compact: true)
                Spacer(minLength: 8)
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(LiveMetric.compactSlots(hero: model.hero, selection: model.compactSecondary)) {
                    MetricTile(metric: $0, model: model, style: .compactSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            Spacer(minLength: controls == .rowing ? 16 : 8)
            switch controls {
            case .rowing: compactRowingControls
            case .small: smallControlRow(width: width)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// Level − value + in one row, End and the main button below, all 96 pt high and 20 pt apart.
    private var compactRowingControls: some View {
        VStack(spacing: Self.railGap) {
            if model.kind == .motorised {
                HStack(spacing: Self.railGap) {
                    levelButton(up: false).frame(width: Self.rowingControl)
                    levelValue(size: 44, compact: true)
                        .frame(maxWidth: .infinity)
                    levelButton(up: true).frame(width: Self.rowingControl)
                }
                .frame(height: Self.rowingControl)
            }
            HStack(spacing: Self.railGap) {
                leadingButton
                    .font(.title3.bold())
                    .buttonStyle(RailButtonStyle(prominent: false, minHeight: Self.rowingControl))
                    .frame(width: Self.compactEndWidth)
                rowingMainButton(stacked: false)
            }
            .frame(height: Self.rowingControl)
        }
    }

    // MARK: Rails layout

    /// Landscape iPhone and short windows (owner draft B, NFR-07, NFR-23): the session controls in a
    /// rail at each edge (End, Pause, Display on the left; level +, value, − on the right), the
    /// metrics and the target, interval or program bar in the centre. No top row.
    private func railsLayout(width: CGFloat) -> some View {
        let rails = model.kind == .motorised ? 2.0 : 1.0
        let centreWidth = width - 2 * Self.railCentreMargin - rails * (Self.railWidth + 2 * Self.railInset)
        return HStack(spacing: 0) {
            leftRail
                .railPanel(edges: [.leading, .vertical])
            railsCentre(sideBySide: centreWidth >= Self.sideBySideWidth)
                .padding(.horizontal, Self.railCentreMargin)
            if model.kind == .motorised {
                rightRail
                    .railPanel(edges: [.trailing, .vertical])
            }
        }
        .onAppear { displaySlots = 2 }
    }

    /// Flat panel behind each rail (S09c Decision 20): secondary background (visible on the white live screen), edge to edge.
    static let railsPanel: Color = {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(.secondarySystemBackground)
        #endif
    }()
    /// Space between a rail's buttons and the edge of its panel.
    static let railInset: CGFloat = 16
    /// Space between the centre and the rail panels.
    static let railCentreMargin: CGFloat = 12

    /// Width of a rail and minimum height of its rowing controls: 15 mm (NFR-22).
    static let railWidth: CGFloat = 104
    static let rowingControl: CGFloat = 96
    /// Gap between adjacent tap targets: 3 mm (NFR-22).
    static let railGap: CGFloat = 20

    private var leftRail: some View {
        VStack(spacing: Self.railGap) {
            leadingButton
                .font(.title3.bold())
                .buttonStyle(RailButtonStyle(prominent: false, minHeight: Self.rowingControl))
            rowingMainButton(stacked: true)
            Button {
                showDisplay = true
            } label: {
                Label("Display", systemImage: "slider.horizontal.3").labelStyle(.iconOnly).font(.title3)
            }
            .buttonStyle(RailButtonStyle(prominent: false, minHeight: 56))
            .accessibilityIdentifier("live.display")
        }
        .frame(width: Self.railWidth)
    }

    /// Start, Pause or Resume as a 15 mm button that takes the free space; `stacked` puts the icon
    /// above the title (rail). Nothing after the end (the rail keeps its height).
    @ViewBuilder private func rowingMainButton(stacked: Bool) -> some View {
        switch model.snapshot.phase {
        case .ready: rowingMainButton("Start", systemImage: "play.fill", stacked: stacked, action: model.onStart)
        case .running: rowingMainButton("Pause", systemImage: "pause.fill", stacked: stacked, action: model.onPause)
        case .paused: rowingMainButton("Resume", systemImage: "play.fill", stacked: stacked, action: model.onResume)
        case .ended: if stacked { Spacer(minLength: Self.rowingControl) }
        }
    }

    private func rowingMainButton(_ title: LocalizedStringKey, systemImage: String, stacked: Bool,
                                  action: @escaping () -> Void) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return Button(action: action) {
            layout {
                Image(systemName: systemImage).font(.system(size: stacked ? 36 : 28, weight: .bold))
                Text(title).font(stacked ? .title3.bold() : .title2.bold()).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .buttonStyle(RailButtonStyle(prominent: true, minHeight: Self.rowingControl, fills: true))
    }

    private var rightRail: some View {
        VStack(spacing: Self.railGap) {
            levelButton(up: true)
            levelValue(size: 44)
            levelButton(up: false)
        }
        .frame(width: Self.railWidth)
    }

    /// Level − or + as a 15 mm rail button that takes the free height (NFR-22).
    private func levelButton(up: Bool) -> some View {
        Button(action: up ? model.onLevelUp : model.onLevelDown) {
            Image(systemName: up ? "plus" : "minus").font(.system(size: 36, weight: .bold))
        }
        .buttonStyle(RailButtonStyle(prominent: false, minHeight: Self.rowingControl, fills: true))
        .disabled(up ? !model.canLevelUp : !model.canLevelDown)
        .accessibilityLabel(up ? Text("Increase level") : Text("Decrease level"))
    }

    /// The level with its caption. During a locked race (UC-14 AC5) the caption reads "Locked for
    /// the race" in place of "Level"; the compact layout keeps "Level" with a lock before it.
    private func levelValue(size: CGFloat, compact: Bool = false) -> some View {
        VStack(spacing: 0) {
            if model.levelLocked && !compact {
                Text("Locked for the race").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            } else {
                HStack(spacing: 2) {
                    // In the caption row, so the value keeps its width (56 pt at 320 pt).
                    if model.levelLocked { Image(systemName: "lock.fill") }
                    Text("Level")
                }
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(verbatim: "\(model.snapshot.level)")
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(levelAccessibilityLabel)
    }

    /// "Level 10" or "Level 10, locked for the race" (UC-14 AC5).
    private var levelAccessibilityLabel: Text {
        model.levelLocked
            ? Text("Level \(model.snapshot.level), locked for the race")
            : Text("Level \(model.snapshot.level)")
    }

    /// Centre width from which the small metrics stand beside the main value, not below it.
    static let sideBySideWidth: CGFloat = 340

    private func railsCentre(sideBySide: Bool) -> some View {
        let small = Array(LiveMetric.compactSlots(hero: model.hero, selection: model.compactSecondary).prefix(2))
        let metrics = sideBySide
            ? AnyLayout(HStackLayout(alignment: .center, spacing: Self.railGap))
            : AnyLayout(VStackLayout(spacing: 8))
        let smallStack = sideBySide ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        // The block is centred: equal margins above and below (S09c Decision 20).
        return VStack(spacing: 8) {
            Spacer(minLength: 0)
            railsStatusLine
            if model.connectionLost { banner }
            metrics {
                MetricTile(metric: model.hero, model: model, style: .railHero)
                    .frame(maxWidth: .infinity)
                smallStack {
                    ForEach(small) {
                        MetricTile(metric: $0, model: model, style: .railSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: sideBySide ? 120 : nil)
            }
            if model.snapshot.target != nil { targetRow(compact: true).padding(.top, 8) }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    /// Phase text, or the workout type label while no phase text shows, and a small Demo badge.
    @ViewBuilder private var railsStatusLine: some View {
        if phaseText != nil || title != nil || model.isDemo {
            HStack(spacing: 8) {
                Group {
                    if let phaseText {
                        Text(phaseText).font(.headline)
                    } else if let title {
                        title.font(.headline).accessibilityIdentifier("live.title")
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                if model.isDemo {
                    Text("Demo")
                        .font(.caption).bold()
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(.tint.opacity(0.2), in: Capsule())
                }
            }
        }
    }

    // MARK: Top row

    /// End or Cancel in the top row: `none` when the rowing control block holds it, `regular` as a
    /// bordered button (small fallback), `rowing` as a 15 mm button (full layout, NFR-22).
    enum TopLeading { case none, regular, rowing }

    /// Equally wide side slots centre the phase text; narrower than this the text gets all the
    /// remaining room instead. A pure rule of the width: a `ViewThatFits` here would sit inside the
    /// candidates of the layout's own `ViewThatFits` (S09d Home crash, stack overflow).
    static func balancedTopRow(width: CGFloat) -> Bool { width >= 360 }

    /// Below this width the small fallback's main button shows only its icon (320 pt phones).
    static func smallMainButtonShowsTitle(width: CGFloat) -> Bool { width >= 360 }

    private func topRow(compact: Bool, leading: TopLeading, balanced: Bool) -> some View {
        topRowContent(compact: compact, leading: leading, balanced: balanced)
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
    }

    @ViewBuilder private var topLeadingButton: some View {
        leadingButton
            .font(.title3.bold())
            .buttonStyle(RailButtonStyle(prominent: false, minHeight: Self.rowingControl))
            .frame(width: 140)
    }

    /// `balanced`: each side slot also holds the other side's button (hidden), so both are equally wide.
    private func topRowContent(compact: Bool, leading: TopLeading, balanced: Bool) -> some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                switch leading {
                case .none: EmptyView()
                case .regular: leadingButton
                case .rowing: topLeadingButton
                }
                if balanced { displayButton(compact: compact).hidden() }
            }
            .fixedSize()
            HStack(spacing: 8) {
                if model.isDemo {
                    Text("Demo")
                        .font(.subheadline).bold()
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.tint.opacity(0.2), in: Capsule())
                }
                VStack(spacing: 0) {
                    if let phaseText {
                        Text(phaseText).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center)
                    }
                    // Workout type label as the title (S06 Decision 23); compact only while no
                    // phase text shows.
                    if let title, !compact || phaseText == nil {
                        title.font(phaseText == nil ? .headline : .subheadline)
                            .foregroundStyle(phaseText == nil ? .primary : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityIdentifier("live.title")
                    }
                }
            }
            .frame(maxWidth: .infinity)
            ZStack(alignment: .trailing) {
                if balanced {
                    switch leading {
                    case .none: EmptyView()
                    case .regular: leadingButton.hidden()
                    case .rowing: topLeadingButton.hidden()
                    }
                }
                displayButton(compact: compact)
            }
            .fixedSize()
        }
    }

    private var leadingButton: some View {
        Group {
            if model.snapshot.phase == .ready {
                Button("Cancel", action: model.onCancel)
            } else {
                Button("End", action: model.onEnd)
            }
        }
        .lineLimit(1)
    }

    /// Type label of an interval workout or program (Decision 19); `nil` for other sessions.
    private var title: Text? {
        switch model.snapshot.target {
        case .intervals(let workout): IntervalFormat.label(workout)
        case .program(let run): IntervalFormat.label(run)
        default: nil
        }
    }

    private var phaseText: LocalizedStringKey? { Self.phaseText(model.snapshot.phase) }

    static func phaseText(_ phase: SessionPhase) -> LocalizedStringKey? {
        switch phase {
        case .ready: "Ready – start rowing"
        case .paused(.user): "Paused – row to continue"
        case .paused(.connection): "Connection lost"
        case .paused(.auto): "Auto-paused"
        case .paused(.console): "Paused at the console"
        case .running, .ended: nil
        }
    }

    /// Opens the display settings sheet. Not a `Menu`: see `LiveDisplaySettingsView`.
    private func displayButton(compact: Bool) -> some View {
        Button {
            showDisplay = true
        } label: {
            if compact {
                Label("Display", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            } else {
                Label("Display", systemImage: "slider.horizontal.3")
            }
        }
        // Large: the bordered icon button is otherwise about 31 pt high, below 7 mm (NFR-22).
        .controlSize(.large)
        .accessibilityIdentifier("live.display")
    }

    private var displaySettings: LiveDisplaySettingsView {
        var settings = LiveDisplaySettingsView(
            hero: model.hero,
            compactSecondary: model.compactSecondary,
            showsCompactSlots: displaySlots > 0,
            compactSlotCount: displaySlots,
            onSetHero: model.onSetHero,
            onSetCompactSecondary: model.onSetCompactSecondary)
        #if os(iOS)
        if let pip, pip.isSupported {
            settings.pipSupported = true
            settings.pipVariant = pip.variant
            settings.pipActive = pip.isActive
            settings.pipPossible = pip.isPossible
            settings.pipStartFailed = pip.lastStartFailed
            settings.pipAutoStart = pipAutoStart
            settings.onSetPiP = { $0 ? pip.start() : pip.stop() }
            settings.onSetPiPAutoStart = { pipAutoStart = $0 }
            settings.pipFormatOffered = pip.offersFormat
            settings.pipFormat = PiPFormat(stored: pipFormatRaw)
            settings.onSetPiPFormat = { pipFormatRaw = $0.rawValue }
        }
        #endif
        return settings
    }

    private var banner: some View {
        Label("Connection lost, reconnecting…", systemImage: "exclamationmark.triangle.fill")
            .font(.headline)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(.yellow, in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: Metrics

    private func grid(columns count: Int, style: MetricTile.Style) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), alignment: .top), count: count)
        let others = LiveMetric.allCases.filter { $0 != model.hero }
        return LazyVGrid(columns: columns, spacing: 16) {
            ForEach(others) { MetricTile(metric: $0, model: model, style: style) }
        }
    }

    // MARK: Target

    @ViewBuilder private func targetRow(compact: Bool) -> some View {
        if let interval = model.interval {
            IntervalProgressView(status: interval, compact: compact, target: model.snapshot.target,
                                 snapshot: model.snapshot, receivedAt: model.snapshotReceivedAt)
        } else if let program = model.program {
            TimedFraction(timed: true, running: model.snapshot.phase == .running, value: programPosition) { position in
                ProgramProgressView(status: program, levelRange: model.levelRange, position: position,
                                    compact: compact)
            }
        } else {
            plainTargetRow(compact: compact)
        }
    }

    /// Position in the program's segments at `now`, running on from the snapshot (0 for other targets).
    private func programPosition(at now: Date) -> Double {
        guard case .program(let run) = model.snapshot.target else { return 0 }
        return run.position(elapsedSeconds: ProgressFraction.elapsedSeconds(
            snapshot: model.snapshot, receivedAt: model.snapshotReceivedAt, now: now))
    }

    @ViewBuilder private func plainTargetRow(compact: Bool) -> some View {
        if let ghost = model.ghost {
            GhostLaneView(status: ghost, snapshot: model.snapshot, compact: compact)
        } else {
            TargetBarView(snapshot: model.snapshot, compact: compact, receivedAt: model.snapshotReceivedAt)
        }
    }

    static func remainingText(_ remaining: Int, target: SessionTarget) -> String {
        switch target {
        case .time, .program: LiveMetric.formatTime(.seconds(remaining))
        case .distance, .calories, .strokes, .intervals: LiveMetric.formatCount(remaining)
        }
    }

    // MARK: Small fallback row

    /// Level control and main button at 60 pt: the compact fallback for frames too short for 15 mm
    /// controls (320 x 480, a short Mac window).
    private func smallControlRow(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            if model.kind == .motorised {
                smallLevelControl
            }
            Spacer(minLength: 0)
            smallMainButton(showsTitle: Self.smallMainButtonShowsTitle(width: width))
        }
    }

    private var smallLevelControl: some View {
        HStack(spacing: 4) {
            Button(action: model.onLevelDown) {
                Image(systemName: "minus").font(.title.bold())
                    .frame(width: compactGlyph.width, height: compactGlyph.height)
            }
            .disabled(!model.canLevelDown)
            .accessibilityLabel(Text("Decrease level"))
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    // Locked race (UC-14 AC5): a lock in the caption row, so the value keeps its
                    // width between the 60 pt buttons and no row is added.
                    if model.levelLocked { Image(systemName: "lock.fill") }
                    Text("Level")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                Text(verbatim: "\(model.snapshot.level)")
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minWidth: 52)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(levelAccessibilityLabel)
            Button(action: model.onLevelUp) {
                Image(systemName: "plus").font(.title.bold())
                    .frame(width: compactGlyph.width, height: compactGlyph.height)
            }
            .disabled(!model.canLevelUp)
            .accessibilityLabel(Text("Increase level"))
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private func smallMainButton(showsTitle: Bool) -> some View {
        switch model.snapshot.phase {
        case .ready:
            smallMainButton("Start", systemImage: "play.fill", showsTitle: showsTitle, action: model.onStart)
        case .running:
            smallMainButton("Pause", systemImage: "pause.fill", showsTitle: showsTitle, action: model.onPause)
        case .paused:
            smallMainButton("Resume", systemImage: "play.fill", showsTitle: showsTitle, action: model.onResume)
        case .ended:
            EmptyView()
        }
    }

    private func smallMainButton(_ title: LocalizedStringKey, systemImage: String, showsTitle: Bool,
                                 action: @escaping () -> Void) -> some View {
        // At 320 pt the 60 pt level buttons leave no room for the title: the button then falls back
        // to its icon (the title stays the accessibility label).
        smallMainButtonBody(Label(title, systemImage: systemImage).labelStyle(IconOrTitleStyle(showsTitle: showsTitle)),
                            action: action)
            .accessibilityLabel(Text(title))
    }

    private func smallMainButtonBody(_ label: some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.headline)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: controlSize - 24, minHeight: controlSize - 16)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

/// Icon and title, or the icon alone.
private struct IconOrTitleStyle: LabelStyle {
    let showsTitle: Bool
    func makeBody(configuration: Configuration) -> some View {
        if showsTitle {
            Label(configuration)
        } else {
            configuration.icon
        }
    }
}

/// Rail button (NFR-22): full rail width, at least `minHeight` high; `fills` takes the free height.
struct RailButtonStyle: ButtonStyle {
    let prominent: Bool
    let minHeight: CGFloat
    var fills = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: fills ? .infinity : minHeight)
            .background(prominent ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.15)),
                        in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}

/// One metric: title, big value, unit. The pace title carries an info popover (UC-09 AC4).
private struct MetricTile: View {
    let metric: LiveMetric
    let model: LiveModel
    let style: Style
    private var snapshot: SessionSnapshot { model.snapshot }
    @State private var showInfo = false

    enum Style {
        case largeHero, hero, reducedHero, largeGrid, grid, compactHero, compactReducedHero, compactSecondary
        case railHero, railSecondary

        var valueSize: CGFloat {
            switch self {
            case .largeHero: 160
            case .hero: 120
            case .reducedHero: 80
            case .largeGrid: 60
            case .grid: 44
            case .compactHero: 96
            case .compactReducedHero: 76
            case .compactSecondary: 32
            case .railHero: 96
            case .railSecondary: 40
            }
        }
        var minimumScale: CGFloat {
            switch self {
            case .largeHero, .hero, .reducedHero, .largeGrid, .grid: 0.5
            case .compactHero, .compactReducedHero, .compactSecondary, .railHero, .railSecondary: 0.3
            }
        }
        /// Value above its unit instead of beside it.
        var stacked: Bool { self == .compactSecondary || self == .railSecondary }
        var zoneFont: Font { stacked ? .caption : .subheadline }
        var titleFont: Font { stacked ? .subheadline : .headline }
        var unitFont: Font {
            switch self {
            case .largeHero, .hero, .reducedHero: .title
            case .largeGrid: .title3
            case .grid: .callout
            case .compactHero, .compactReducedHero, .railHero: .title3
            case .compactSecondary, .railSecondary: .caption
            }
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            // The info button is an overlay so its 44 pt hit area does not push the
            // pace value below the values of the neighbouring tiles.
            Text(metric.title).font(style.titleFont).foregroundStyle(.secondary)
                .overlay(alignment: .trailing) {
                    if metric == .pace {
                        Button {
                            showInfo = true
                        } label: {
                            Image(systemName: "info.circle")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Pace info"))
                        .offset(x: 40)
                        .popover(isPresented: $showInfo) {
                            Text("Pace is calculated from the distance the console reports.")
                                .padding()
                                .frame(maxWidth: 300)
                                .presentationCompactAdaptation(.popover)
                        }
                    }
                }
            let stacked = style.stacked
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
            layout {
                Text(verbatim: metric.value(in: snapshot))
                    .font(.system(size: style.valueSize, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(style.minimumScale)
                if let unit = metric.unit(in: snapshot) {
                    Text(unit).font(style.unitFont).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if metric == .heartRate, snapshot.heartRate != nil { zoneRow }
        }
        .accessibilityElement(children: .contain)
    }

    /// Zone badge ("Z3", text plus colour, NFR-09) and the source of the value (UC-03 AC3).
    private var zoneRow: some View {
        HStack(spacing: 6) {
            if let zone = model.heartRateZone {
                Text(verbatim: "Z\(zone)")
                    .font(style.zoneFont.bold())
                    .foregroundStyle(HeartRateZoneStyle.textColor(zone))
                    .padding(.horizontal, 8).padding(.vertical, 1)
                    .background(HeartRateZoneStyle.color(zone), in: Capsule())
                    .accessibilityIdentifier("live.hrZone")
            }
            switch model.heartRateSource {
            case .strap: Text("Strap").font(style.zoneFont).foregroundStyle(.secondary)
            case .rower: Text("Rower").font(style.zoneFont).foregroundStyle(.secondary)
            case nil: EmptyView()
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: HeartRateZoneStyle.accessibilityLabel(
            heartRate: snapshot.heartRate ?? 0, zone: model.heartRateZone)))
    }
}

#if DEBUG
#Preview("Running") { LiveView(model: Fixtures.live(Fixtures.snapshot())) }
#Preview("Ready") { LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .ready, elapsed: .zero, distance: 0, strokes: 0, calories: 0, pace: nil))) }
#Preview("Paused") { LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .paused(.user), strokeRate: nil, pace: nil))) }
#Preview("Connection lost") { LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .paused(.connection)), connectionLost: true)) }
#Preview("Compact") { LiveView(model: Fixtures.live(Fixtures.snapshot())).frame(width: 320, height: 480) }
#Preview("Compact iPhone SE 375 x 647") {
    LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork), connectionLost: true)).frame(width: 375, height: 647)
}
#Preview("Compact tall") { LiveView(model: Fixtures.live(Fixtures.snapshot(level: 24))).frame(width: 320, height: 700) }
#Preview("Compact worst case") {
    LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .paused(.connection), distance: 42_195, level: 24, target: .distance(meters: 50_000), progress: 0.84, remaining: 7_805), connectionLost: true))
        .frame(width: 320, height: 480)
}
#Preview("HR zone 3, strap") { LiveView(model: Fixtures.live(Fixtures.snapshot(heartRate: 140), heartRateZone: 3, heartRateSource: .strap)) }
#Preview("HR hero zone 5") { LiveView(model: Fixtures.live(Fixtures.snapshot(heartRate: 178), hero: .heartRate, heartRateZone: 5, heartRateSource: .strap)) }
#Preview("HR no zone, rower, compact") { LiveView(model: Fixtures.live(Fixtures.snapshot(heartRate: 88), heartRateSource: .rower)).frame(width: 320, height: 480) }
#Preview("Interval work") { LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork))) }
#Preview("Interval rest countdown") { LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalRestCountdown, level: 4))) }
#Preview("Interval last work") { LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalLastWork))) }
#Preview("Interval compact") { LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork))).frame(width: 320, height: 480) }
#Preview("Program") { LiveView(model: Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus))) }
#Preview("Program last segment, max offset") { LiveView(model: Fixtures.live(Fixtures.programSnapshot(Fixtures.programLastSegment))) }
#Preview("Program compact") { LiveView(model: Fixtures.live(Fixtures.programSnapshot(Fixtures.programStatus))).frame(width: 320, height: 480) }
#Preview("Landscape SE 667 x 375") { LiveView(model: Fixtures.live(Fixtures.snapshot(heartRate: 140), heartRateZone: 3, heartRateSource: .strap)).frame(width: 667, height: 375) }
#Preview("Landscape ghost") { LiveView(model: Fixtures.ghostLive(lead: -8, own: 0.4, ghost: 0.42)).frame(width: 750, height: 381) }
#Preview("Landscape connection lost") {
    LiveView(model: Fixtures.live(Fixtures.snapshot(phase: .paused(.connection), distance: 42_195, level: 24, target: .distance(meters: 50_000), progress: 0.84, remaining: 7_805), connectionLost: true))
        .frame(width: 667, height: 375)
}
#Preview("Rails 520 x 480") { LiveView(model: Fixtures.live(Fixtures.intervalSnapshot(Fixtures.intervalWork))).frame(width: 520, height: 480) }
#Preview("Target") { LiveView(model: Fixtures.live(Fixtures.snapshot(distance: 800, target: .distance(meters: 2000), progress: 0.4, remaining: 1200))) }
#Preview("Race, level locked") { LiveView(model: Fixtures.raceLockedLive()) }
#Preview("Race, level locked, compact") { LiveView(model: Fixtures.raceLockedLive()).frame(width: 320, height: 480) }
#Preview("Race, level locked, landscape") { LiveView(model: Fixtures.raceLockedLive()).frame(width: 750, height: 381) }
#Preview("Calorie target on the estimate") { LiveView(model: Fixtures.calorieLive()) }
#Preview("Calorie target on the estimate, compact") { LiveView(model: Fixtures.calorieLive()).frame(width: 320, height: 568) }
#endif

/// Rows of the live screen, top to bottom (S09c Decision 21).
enum LiveRow: Equatable { case status, hero, progress, metrics, controls }

enum LiveLayout {
    /// Order of the rows in a layout. The progress row (target, interval, program or ghost lanes)
    /// sits directly below the hero. The rails layout holds its controls in the side rails, so its
    /// centre has no `controls` row.
    static func rows(for layout: LiveView.Layout, hasProgress: Bool) -> [LiveRow] {
        let progress: [LiveRow] = hasProgress ? [.progress] : []
        switch layout {
        case .full, .compact: return [.status, .hero] + progress + [.metrics, .controls]
        case .rails: return [.status, .hero, .metrics] + progress
        }
    }
}

extension View {
    /// The flat rail panel: grouped background edge to edge on its own side, buttons inset by 16 pt.
    func railPanel(edges: Edge.Set) -> some View {
        padding(LiveView.railInset)
            .frame(maxHeight: .infinity)
            .background(LiveView.railsPanel.ignoresSafeArea(edges: edges))
    }
}
