import RowerKit
import SwiftUI

/// Which PiP drawing is used: the iPad's (and default), the iPhone's smaller canvas (S11a Decision 4)
/// or the iPad's wide strip (S11c Decision 14).
enum PiPLayoutVariant: Equatable {
    case regular, phone, wide

    /// The iPhone keeps its own drawing whatever the format; elsewhere the format decides.
    static func variant(isPhone: Bool, format: PiPFormat) -> PiPLayoutVariant {
        if isPhone { return .phone }
        return format == .wide ? .wide : .regular
    }
}

/// The Picture in Picture window (UC-29 AC1, S11 Decision 13): hero left, three values right, the
/// bar or program profile below and a level bar at the right edge. Drawn at 300 × 169 pt; follows
/// the system appearance. Fixed font sizes (rowing screens, NFR-09). No `ViewThatFits`.
/// The `.phone` variant (S11a Decision 5) is drawn at 200 × 113 pt with larger relative fonts, the
/// `.wide` strip (S11c Decision 14) at 600 × 100 pt in one row.
struct PiPContentView: View {
    let content: PiPContent
    var variant: PiPLayoutVariant = .regular

    static func size(_ variant: PiPLayoutVariant = .regular) -> CGSize {
        switch variant {
        case .regular: CGSize(width: 300, height: 169)
        case .phone: CGSize(width: 200, height: 113)
        case .wide: CGSize(width: 600, height: 100)
        }
    }
    static let margin: CGFloat = 16
    /// Right inset with a level bar: 16 pt edge + the pointer and the track.
    static let levelInset: CGFloat = 58

    /// Hero column: 1.3 parts against 1 part for the three values, 10 pt apart.
    static func heroWidth(hasLevel: Bool) -> CGFloat {
        let content = size().width - margin - (hasLevel ? levelInset : margin)
        return ((content - 10) * 1.3 / 2.3).rounded()
    }

    @Environment(\.colorScheme) private var scheme

    private var background: Color { scheme == .dark ? Color(white: 0.07) : .white }
    private var dimmed: Bool { if case .paused = content.mode { true } else { false } }

    var body: some View {
        switch variant {
        case .regular: regularBody
        case .phone: phoneBody
        case .wide: wideBody
        }
    }

    private var regularBody: some View {
        ZStack(alignment: .trailing) {
            background
            Group {
                if case .finished(let title) = content.mode { finished(title) } else { running }
            }
            .padding(.leading, Self.margin)
            .padding(.trailing, content.level == nil ? Self.margin : Self.levelInset)
            .padding(.vertical, Self.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if let level = content.level {
                levelBar(level, metrics: .regular).opacity(dimmed ? 0.55 : 1)
            }
        }
        .frame(width: Self.size().width, height: Self.size().height)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
    }

    // MARK: Running, paused, cooldown

    private var running: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusLine
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    heroView.frame(width: Self.heroWidth(hasLevel: content.level != nil), alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(content.secondary.enumerated()), id: \.offset) { _, value in
                            secondaryView(value)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                progressView
            }
            .opacity(dimmed ? 0.55 : 1)
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    @ViewBuilder private var statusLine: some View {
        switch content.mode {
        case .paused(let phase):
            if let text = LiveView.phaseText(phase) {
                Text(text).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.yellow)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        case .cooldown:
            Text("Cooldown").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.cyan)
        default:
            EmptyView()
        }
    }

    private var heroView: some View {
        VStack(alignment: .leading, spacing: 0) {
            label(content.hero)
            HStack(alignment: .center, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: content.hero.text)
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                    if let unit = Self.unit(content.hero) {
                        Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.4)
                zoneBadge(content.hero, size: 14)
            }
        }
    }

    /// The zone badge "Z4" after a heart rate value (S11c Decision 11), centred on the digits.
    @ViewBuilder private func zoneBadge(_ value: PiPContent.Value, size: CGFloat) -> some View {
        if let zone = value.zone {
            Text(verbatim: "Z\(zone)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .foregroundStyle(HeartRateZoneStyle.textColor(zone))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, size * 0.4).padding(.vertical, size * 0.1)
                .background(HeartRateZoneStyle.color(zone), in: Capsule())
        }
    }

    private func secondaryView(_ value: PiPContent.Value) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            label(value)
            HStack(alignment: .center, spacing: 4) {
                Text(verbatim: value.text)
                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                zoneBadge(value, size: 11)
            }
        }
    }

    /// The metric title, small and secondary (the unit stays next to the hero value only).
    private func label(_ value: PiPContent.Value) -> some View {
        Text(value.metric.title).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
    }

    static func unit(_ value: PiPContent.Value) -> LocalizedStringKey? {
        value.metric == .calories ? CalorieText.unitKey(value.isEstimate) : value.metric.unit
    }

    @ViewBuilder private var progressView: some View {
        if let progress = content.progress {
            bar(progress)
        } else if let program = content.program {
            VStack(alignment: .leading, spacing: 2) {
                ProgramProfileChart(levels: program.levels, range: program.range, position: program.position,
                                    showsMarker: true, height: 26)
                Text(verbatim: program.text).font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func bar(_ progress: PiPProgress, height: CGFloat = 16, fontSize: CGFloat = 11) -> some View {
        // No `clipShape` (S11a F2): a clip mask is an offscreen pass, and the frames rendered in the
        // background on the iPad 6 lost everything drawn after the bar (the level pointer). The rounded
        // ends are drawn as shapes instead.
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Self.barRadius).fill(.quaternary)
            GeometryReader { geometry in
                let fill = geometry.size.width * progress.fraction
                let trailing = Self.barFillTrailingRadius(width: geometry.size.width, fill: fill)
                UnevenRoundedRectangle(topLeadingRadius: Self.barRadius, bottomLeadingRadius: Self.barRadius,
                                       bottomTrailingRadius: trailing, topTrailingRadius: trailing)
                    .fill(Self.color(progress.tint))
                    .frame(width: fill)
            }
            HStack(spacing: 6) {
                Text(verbatim: progress.leading).bold()
                Spacer(minLength: 4)
                if let trailing = progress.trailing { Text(verbatim: trailing) }
            }
            .font(.system(size: fontSize).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, 6)
        }
        .frame(height: height)
    }

    static let barRadius: CGFloat = 5

    /// The fill's right corners: square while the fill ends clear of the bar's rounded end, rounding
    /// up to the bar's radius over the last `barRadius` points (inside the bar's corner at every width).
    static func barFillTrailingRadius(width: CGFloat, fill: CGFloat) -> CGFloat {
        min(max(barRadius - (width - fill), 0), barRadius)
    }

    static func color(_ tint: PiPTint) -> Color {
        switch tint {
        case .normal: Color.blue.opacity(0.55)
        case .ahead: Color.green.opacity(0.65)
        case .behind: Color.red.opacity(0.65)
        case .intervalWork: IntervalProgressView.workColor.opacity(0.75)
        case .intervalRest: IntervalProgressView.restColor.opacity(0.75)
        }
    }

    // MARK: Level bar

    /// Width of the level column: the pointer with its number and the track at the right.
    static let levelColumnWidth: CGFloat = 34
    /// Distance of the level column from the right edge.
    static let levelTrailing: CGFloat = 16
    static let trackWidth: CGFloat = 6
    /// The pointer's right edge sits this far from the column's right edge (track + 2 pt gap).
    static let pointerTrailing: CGFloat = 8
    /// The track runs from the top to the bottom margin.
    static var trackHeight: CGFloat { size().height - 2 * margin }

    /// Sizes of the level bar per layout (regular, wide strip).
    struct LevelBarMetrics {
        var column: CGFloat
        var trackWidth: CGFloat
        var pointerTrailing: CGFloat
        var trackHeight: CGFloat
        var trailing: CGFloat
        var vertical: CGFloat
        var numberSize: CGFloat
        var arrowSize: CGFloat

        static var regular: LevelBarMetrics {
            LevelBarMetrics(column: PiPContentView.levelColumnWidth, trackWidth: PiPContentView.trackWidth,
                            pointerTrailing: PiPContentView.pointerTrailing, trackHeight: PiPContentView.trackHeight,
                            trailing: PiPContentView.levelTrailing, vertical: PiPContentView.margin, numberSize: 13, arrowSize: 8)
        }

        /// The strip: an 8 pt track over the full height between the 10 pt margins, a smaller pointer.
        static var wide: LevelBarMetrics {
            LevelBarMetrics(column: 30, trackWidth: 8, pointerTrailing: 10,
                            trackHeight: PiPContentView.size(.wide).height - 2 * PiPContentView.wideVertical,
                            trailing: PiPContentView.wideMargin, vertical: PiPContentView.wideVertical, numberSize: 12, arrowSize: 7)
        }
    }

    /// Vertical track over the level range (lowest at the bottom) and a pointer with the level number.
    /// Fixed frame and `.position` (S11a Decision 1): no `GeometryReader`, no `offset`.
    private func levelBar(_ level: PiPLevel, metrics: LevelBarMetrics) -> some View {
        let track = metrics.trackHeight
        let pointerWidth = metrics.column - metrics.pointerTrailing
        return ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(colors: [Color.gray.opacity(0.35), Color.gray], startPoint: .top,
                                     endPoint: .bottom).opacity(0.9))
                .frame(width: metrics.trackWidth, height: track)
                .position(x: metrics.column - metrics.trackWidth / 2, y: track / 2)
            HStack(spacing: 2) {
                Text(verbatim: "\(level.current)").font(.system(size: metrics.numberSize, weight: .bold).monospacedDigit())
                Image(systemName: "arrowtriangle.right.fill").font(.system(size: metrics.arrowSize))
            }
            .fixedSize()
            .frame(width: pointerWidth, height: PiPLevel.pointerHeight, alignment: .trailing)
            .position(x: pointerWidth / 2, y: level.pointerCenterY(trackHeight: track))
        }
        .frame(width: metrics.column, height: track)
        .padding(.trailing, metrics.trailing)
        .padding(.vertical, metrics.vertical)
    }

    // MARK: Phone variant (S11a Decision 5)

    static let phoneMargin: CGFloat = 10

    /// The values the phone variant shows next to the hero: the first two.
    static func shownSecondary(_ content: PiPContent, variant: PiPLayoutVariant) -> [PiPContent.Value] {
        variant == .phone ? Array(content.secondary.prefix(2)) : content.secondary
    }

    /// The level badge on the phone: running, Just row and cooldown; not while paused, on a manual
    /// rower or when finished.
    static func phoneBadgeLevel(_ content: PiPContent) -> Int? {
        switch content.mode {
        case .live, .cooldown: content.level?.current
        case .paused, .finished: nil
        }
    }

    /// Whether the progress bar or program profile is drawn (not while paused, finished or in the cooldown).
    static func phoneShowsBarLine(_ content: PiPContent) -> Bool {
        guard case .live = content.mode else { return false }
        return content.progress != nil || content.program != nil
    }

    /// The bar's one text on the phone (draft A): the phase for intervals ("Work 3/8"), otherwise the
    /// right-hand text (remaining "1,880 m left", ghost lead "+12 m ahead"), the left one as fallback.
    static func phoneBarText(_ progress: PiPProgress) -> String {
        switch progress.tint {
        case .intervalWork, .intervalRest: progress.leading
        case .normal, .ahead, .behind: progress.trailing ?? progress.leading
        }
    }

    private var phoneBody: some View {
        ZStack {
            background
            Group {
                if case .finished(let title) = content.mode { phoneFinished(title) } else { phoneRunning }
            }
            .padding(Self.phoneMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(width: Self.size(.phone).width, height: Self.size(.phone).height)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
    }

    private var phoneRunning: some View {
        let inner = Self.size(.phone).width - 2 * Self.phoneMargin
        let heroWidth = ((inner - 8) * 1.25 / 2.25).rounded()
        return VStack(alignment: .leading, spacing: 7) {
            phoneStatusLine
            HStack(alignment: .top, spacing: 8) {
                phoneHero.frame(width: heroWidth, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(Self.shownSecondary(content, variant: .phone).enumerated()), id: \.offset) { _, value in
                        VStack(alignment: .leading, spacing: 0) {
                            phoneLabel(value)
                            HStack(alignment: .center, spacing: 3) {
                                Text(verbatim: value.text)
                                    .font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
                                    .lineLimit(1).minimumScaleFactor(0.5)
                                zoneBadge(value, size: 11)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(dimmed ? 0.55 : 1)
            phoneBarLine
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    @ViewBuilder private var phoneStatusLine: some View {
        switch content.mode {
        case .paused(let phase):
            if let text = LiveView.phaseText(phase) {
                Text(text).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Color.yellow)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        case .cooldown:
            // The badge shares the status line: a third line would squeeze the values (113 pt canvas).
            HStack(spacing: 6) {
                Text("Cooldown").font(.system(size: 12.5, weight: .bold)).foregroundStyle(Color.cyan)
                Spacer(minLength: 0)
                if let badge = Self.phoneBadgeLevel(content) { phoneBadge(badge) }
            }
        default:
            EmptyView()
        }
    }

    private var phoneHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            phoneLabel(content.hero)
            HStack(alignment: .center, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: content.hero.text)
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                    if let unit = Self.unit(content.hero) {
                        Text(unit).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                zoneBadge(content.hero, size: 11)
            }
        }
    }

    private func phoneLabel(_ value: PiPContent.Value) -> some View {
        Text(value.metric.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// Bar or profile and the level badge on one line; the badge alone (right-aligned) without a bar.
    @ViewBuilder private var phoneBarLine: some View {
        // Only while live: in the cooldown the badge sits on the status line, paused and finished have none.
        let badge: Int? = if case .live = content.mode { content.level?.current } else { nil }
        let showsBar = Self.phoneShowsBarLine(content)
        if showsBar || badge != nil {
            HStack(spacing: 6) {
                if showsBar {
                    if let progress = content.progress {
                        bar(PiPProgress(fraction: progress.fraction, leading: Self.phoneBarText(progress), trailing: nil,
                                        tint: progress.tint), height: 17, fontSize: 11.5)
                    } else if let program = content.program {
                        ProgramProfileChart(levels: program.levels, range: program.range, position: program.position,
                                            showsMarker: true, height: 17)
                    }
                } else {
                    Spacer(minLength: 0)
                }
                if let badge { phoneBadge(badge) }
            }
        }
    }

    private func phoneBadge(_ level: Int) -> some View {
        Text("L \(level)")
            .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 5).frame(height: 17)
            .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
    }

    private func phoneFinished(_ title: CooldownTitle) -> some View {
        VStack(spacing: 3) {
            Group {
                if title == .workoutComplete { Text("Workout complete") } else { Text("Target reached") }
            }
            .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.teal)
            phoneLabel(content.hero)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: content.hero.text)
                    .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                if let unit = Self.unit(content.hero) {
                    Text(unit).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            Text("Open Rudero to cool down or finish.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Wide strip (S11c Decision 14)

    static let wideMargin: CGFloat = 14
    static let wideVertical: CGFloat = 10
    /// Right inset with a level bar: the 14 pt edge, the level column and an 8 pt gap.
    static var wideLevelInset: CGFloat { wideMargin + LevelBarMetrics.wide.column + 8 }
    static let wideHeroWidth: CGFloat = 190

    private var wideBody: some View {
        ZStack(alignment: .trailing) {
            background
            Group {
                if case .finished(let title) = content.mode { wideFinished(title) } else { wideRunning }
            }
            .padding(.leading, Self.wideMargin)
            .padding(.trailing, content.level == nil ? Self.wideMargin : Self.wideLevelInset)
            .padding(.vertical, Self.wideVertical)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if let level = content.level {
                levelBar(level, metrics: .wide).opacity(dimmed ? 0.55 : 1)
            }
        }
        .frame(width: Self.size(.wide).width, height: Self.size(.wide).height)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
    }

    /// One row: the hero (the status line in place of its label) and the three values; the thin bar
    /// or the flat program profile below.
    private var wideRunning: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                wideHero.frame(width: Self.wideHeroWidth, alignment: .leading)
                ForEach(Array(content.secondary.enumerated()), id: \.offset) { _, value in
                    wideValue(value).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            wideProgress.opacity(dimmed ? 0.55 : 1)
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    /// The hero's label, or the status ("Paused", "Connection lost", "Cooldown") in its place.
    @ViewBuilder private var wideHeroLabel: some View {
        switch content.mode {
        case .paused(let phase):
            if let text = LiveView.phaseText(phase) {
                Text(text).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.yellow)
                    .lineLimit(1).minimumScaleFactor(0.7)
            } else {
                label(content.hero)
            }
        case .cooldown:
            Text("Cooldown").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.cyan).lineLimit(1)
        default:
            label(content.hero)
        }
    }

    private var wideHero: some View {
        VStack(alignment: .leading, spacing: 0) {
            wideHeroLabel
            HStack(alignment: .center, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: content.hero.text)
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    if let unit = Self.unit(content.hero) {
                        Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                zoneBadge(content.hero, size: 14)
            }
            .opacity(dimmed ? 0.55 : 1)
        }
    }

    private func wideValue(_ value: PiPContent.Value) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            label(value)
            HStack(alignment: .center, spacing: 4) {
                Text(verbatim: value.text)
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                zoneBadge(value, size: 11)
            }
        }
        .opacity(dimmed ? 0.55 : 1)
    }

    /// A 6 pt bar without text (target, interval, ghost) or the program profile 14 pt high.
    @ViewBuilder private var wideProgress: some View {
        if let progress = content.progress {
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                GeometryReader { geometry in
                    Capsule().fill(Self.color(progress.tint))
                        .frame(width: geometry.size.width * progress.fraction)
                }
            }
            .frame(height: 6)
        } else if let program = content.program {
            ProgramProfileChart(levels: program.levels, range: program.range, position: program.position,
                                showsMarker: true, height: 14)
        }
    }

    /// "Target reached" and the result in one row, no hint.
    private func wideFinished(_ title: CooldownTitle) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 20) {
            Group {
                if title == .workoutComplete { Text("Workout complete") } else { Text("Target reached") }
            }
            .font(.system(size: 18, weight: .bold)).foregroundStyle(Color.teal).lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                label(content.hero)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: content.hero.text)
                        .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                    if let unit = Self.unit(content.hero) {
                        Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Finished

    private func finished(_ title: CooldownTitle) -> some View {
        VStack(spacing: 4) {
            Group {
                if title == .workoutComplete { Text("Workout complete") } else { Text("Target reached") }
            }
            .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.teal)
            label(content.hero)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: content.hero.text)
                    .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                if let unit = Self.unit(content.hero) {
                    Text(unit).font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.4)
            Text("Open Rudero to cool down or finish.").font(.system(size: 11)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension PiPContentView {
    /// One PiP frame as a bitmap of `size(variant)` × `scale`, drawn by Core Graphics into a CPU bitmap
    /// context (S11a F2) instead of `ImageRenderer.cgImage`: the frames are rendered in the background
    /// as well, where an app must not use the GPU, and on the iPad 6 (iOS 17) background frames of an
    /// interval workout lost the level pointer. `nil` if the context cannot be created.
    @MainActor static func renderImage(_ content: PiPContent, variant: PiPLayoutVariant, scheme: ColorScheme,
                                       scale: CGFloat) -> CGImage? {
        let size = size(variant)
        let renderer = ImageRenderer(content: PiPContentView(content: content, variant: variant)
            .environment(\.colorScheme, scheme))
        renderer.proposedSize = ProposedViewSize(size)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        renderer.render(rasterizationScale: scale) { _, draw in draw(context) }
        return context.makeImage()
    }
}

#if DEBUG
#Preview("Running, distance target") {
    PiPContentView(content: Fixtures.pip(.running))
}
#Preview("Paused") { PiPContentView(content: Fixtures.pip(.paused)) }
#Preview("Connection lost") { PiPContentView(content: Fixtures.pip(.connectionLost)) }
#Preview("Interval") { PiPContentView(content: Fixtures.pip(.interval)) }
#Preview("Program") { PiPContentView(content: Fixtures.pip(.program)) }
#Preview("Ghost") { PiPContentView(content: Fixtures.pip(.ghost)) }
#Preview("Just row") { PiPContentView(content: Fixtures.pip(.justRow)) }
#Preview("Target reached") { PiPContentView(content: Fixtures.pip(.targetReached)) }
#Preview("Cooldown") { PiPContentView(content: Fixtures.pip(.cooldown)) }
#Preview("Manual rower") { PiPContentView(content: Fixtures.pip(.manual)) }
#Preview("Lowest level") { PiPContentView(content: Fixtures.pipLevel(1, range: 1...24)) }
#Preview("Highest level") { PiPContentView(content: Fixtures.pipLevel(24, range: 1...24)) }
#Preview("Phone: running") { PiPContentView(content: Fixtures.pip(.running), variant: .phone) }
#Preview("Phone: paused") { PiPContentView(content: Fixtures.pip(.paused), variant: .phone) }
#Preview("Phone: connection lost") { PiPContentView(content: Fixtures.pip(.connectionLost), variant: .phone) }
#Preview("Phone: interval") { PiPContentView(content: Fixtures.pip(.interval), variant: .phone) }
#Preview("Phone: program") { PiPContentView(content: Fixtures.pip(.program), variant: .phone) }
#Preview("Phone: ghost") { PiPContentView(content: Fixtures.pip(.ghost), variant: .phone) }
#Preview("Phone: Just row") { PiPContentView(content: Fixtures.pip(.justRow), variant: .phone) }
#Preview("Phone: target reached") { PiPContentView(content: Fixtures.pip(.targetReached), variant: .phone) }
#Preview("Phone: cooldown") { PiPContentView(content: Fixtures.pip(.cooldown), variant: .phone) }
#Preview("Phone: manual rower") { PiPContentView(content: Fixtures.pip(.manual), variant: .phone) }
#Preview("Zone in hero") { PiPContentView(content: Fixtures.pip(.zoneHero)) }
#Preview("Zone in a secondary value") { PiPContentView(content: Fixtures.pip(.zoneSecondary)) }
#Preview("Phone: zone in hero") { PiPContentView(content: Fixtures.pip(.zoneHero), variant: .phone) }
#Preview("Phone: zone in a secondary value") { PiPContentView(content: Fixtures.pip(.zoneSecondary), variant: .phone) }
#Preview("Wide: running") { PiPContentView(content: Fixtures.pip(.running), variant: .wide) }
#Preview("Wide: zone in a value") { PiPContentView(content: Fixtures.pip(.zoneSecondary), variant: .wide) }
#Preview("Wide: zone in hero") { PiPContentView(content: Fixtures.pip(.zoneHero), variant: .wide) }
#Preview("Wide: paused") { PiPContentView(content: Fixtures.pip(.paused), variant: .wide) }
#Preview("Wide: connection lost") { PiPContentView(content: Fixtures.pip(.connectionLost), variant: .wide) }
#Preview("Wide: program") { PiPContentView(content: Fixtures.pip(.program), variant: .wide) }
#Preview("Wide: interval") { PiPContentView(content: Fixtures.pip(.interval), variant: .wide) }
#Preview("Wide: ghost") { PiPContentView(content: Fixtures.pip(.ghost), variant: .wide) }
#Preview("Wide: target reached") { PiPContentView(content: Fixtures.pip(.targetReached), variant: .wide) }
#Preview("Wide: cooldown") { PiPContentView(content: Fixtures.pip(.cooldown), variant: .wide) }
#Preview("Wide: no level bar") { PiPContentView(content: Fixtures.pip(.manual), variant: .wide) }
#Preview("Wide: dark, running") {
    PiPContentView(content: Fixtures.pip(.running), variant: .wide).environment(\.colorScheme, .dark)
}
#Preview("Dark, running") { PiPContentView(content: Fixtures.pip(.running)).environment(\.colorScheme, .dark) }
#endif
