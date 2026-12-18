import RowerKit
import SwiftUI

/// The weekly goal card on Home: "Set weekly goal" without a goal, the ring with a goal (UC-20 AC2,
/// AC4). The card opens the goal dialog; a separate 44 pt "…" menu in the corner offers "Weekly
/// goal" and "Hide from Home" (AC5), kept 20 pt outside the card's tap area (NFR-22). No context
/// menu, so a long press does nothing else.
struct WeeklyGoalHomeView: View {
    let state: WeeklyGoalHome
    /// Ring above the text, centred (wide Home); otherwise ring and text side by side.
    var isStacked = false
    /// The card takes the height it is offered (wide Home: the height of the start buttons).
    var fillsHeight = false
    /// Large Home (iPad): a bigger ring and value, read from the rowing seat.
    var isLarge = false
    var onOpen: () -> Void = {}
    var onHide: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch state {
        case .hidden:
            EmptyView()
        case .setButton:
            card(id: "home.weeklyGoal.set") {
                ring(fraction: 0, symbol: "plus")
                Text("Set weekly goal").font(isLarge ? .title2.bold() : .headline)
                    // One line beside the ring; stacked and large text may wrap.
                    .lineLimit(isStacked || typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.7)
            }
        case .loading:
            // The store is not open yet (NFR-24): the empty ring with a progress view in it.
            card(id: "home.weeklyGoal.loading") {
                ring(fraction: 0, symbol: nil)
                    .overlay { ProgressView() }
                Text("Weekly goal").font(isLarge ? .title2.bold() : .headline)
                    .lineLimit(isStacked || typeSize.isAccessibilitySize ? nil : 1)
                    .minimumScaleFactor(0.7)
            }
        case .ring(let progress, let goal, let streak, let longest):
            card(id: "home.weeklyGoal.ring") {
                ring(fraction: progress.goal > 0 ? min(progress.value / progress.goal, 1) : 0,
                     symbol: progress.met ? "checkmark" : nil)
                VStack(alignment: textAlignment, spacing: 4) {
                    // Value and unit stay on one line; a narrow card shrinks the text instead.
                    Text(verbatim: WeeklyGoalHome.ringText(progress: progress, goal: goal))
                        .font(isLarge ? .title.bold() : .title3.bold()).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if progress.met { Text("Goal reached").font(.headline).foregroundStyle(.tint) }
                    if WeeklyGoalHome.showsStreak(longest: longest) {
                        streakView(streak: streak, longest: longest)
                    }
                }
            }
        }
    }

    /// Beside the start block on a short screen (iPhone landscape): a smaller ring leaves the text
    /// room for one line.
    private var isCompact: Bool { fillsHeight && !isStacked }

    private var textAlignment: HorizontalAlignment { isStacked ? .center : .leading }

    /// "Streak: 3 weeks · Longest: 5" on one line, or deliberately on two ("3 weeks" / "Longest: 5").
    private func streakView(streak: Int, longest: Int) -> some View {
        let lines = WeeklyGoalHome.streakLines(streak: streak, longest: longest)
        let flame = Image(systemName: "flame.fill").foregroundStyle(.orange)
        // One row where it fits, else deliberately two lines (a pure width rule in `OneLineOrStacked`,
        // no nested `ViewThatFits`).
        return OneLineOrStacked(spacing: 8, stackedSpacing: 2, leading: !isStacked) {
            Label { Text(verbatim: lines.streak) } icon: { flame }
            Text(verbatim: lines.longest)
        }
        .lineLimit(1)
        .font(isLarge ? .title3 : .subheadline).foregroundStyle(.secondary)
    }

    /// The whole card opens the dialog except a trailing notch, where the menu sits centred 20 pt
    /// clear of the tap area (NFR-22).
    private func card<Content: View>(id: String, @ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize || isStacked
            ? AnyLayout(VStackLayout(alignment: isStacked ? .center : .leading, spacing: 16))
            : AnyLayout(HStackLayout(spacing: isCompact ? 12 : 16))
        return Button(action: onOpen) {
            layout { content() }
                .multilineTextAlignment(isStacked ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
                // Side by side: the text keeps clear of the menu corner. Stacked: the content is centred.
                .padding(.trailing, isStacked ? 0 : Self.menuCorner - 16)
                .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil,
                       alignment: isStacked ? .center : .leading)
                .frame(minHeight: 88)
                .contentShape(CornerCutShape(corner: Self.menuCorner, atTop: Self.menuAlignment(isLarge: isLarge, fillsHeight: fillsHeight) == .topTrailing,
                                              rightToLeft: layoutDirection == .rightToLeft))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: Self.menuAlignment(isLarge: isLarge, fillsHeight: fillsHeight)) { menu }
    }

    /// The "…" sits top right on a large card or one that fills the height (the tall wide-Home card),
    /// vertically centred on the one-row card.
    nonisolated static func menuAlignment(isLarge: Bool, fillsHeight: Bool) -> Alignment {
        isLarge || fillsHeight ? .topTrailing : .trailing
    }

    /// Menu inset (8) + menu (44) + gap to the tap area (20).
    private static let menuCorner: CGFloat = 72
    @Environment(\.layoutDirection) private var layoutDirection

    private var menu: some View {
        Menu {
            Button("Weekly goal", systemImage: "target", action: onOpen)
            Button("Hide from Home", systemImage: "eye.slash", action: onHide)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("Weekly goal options"))
        .accessibilityIdentifier("home.weeklyGoal.menu")
        .padding(.trailing, 8)
        .padding(.top, Self.menuAlignment(isLarge: isLarge, fillsHeight: fillsHeight) == .topTrailing ? 8 : 0)
    }

    private func ring(fraction: Double, symbol: String?) -> some View {
        let size: CGFloat = isLarge ? 140 : isCompact ? 52 : 64
        let line: CGFloat = isLarge ? 16 : isCompact ? 8 : 10
        return ZStack {
            Circle().stroke(.quaternary, lineWidth: line)
            Circle().trim(from: 0, to: fraction)
                .stroke(.tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let symbol { Image(systemName: symbol).font(isLarge ? .largeTitle.bold() : .title3.bold()).foregroundStyle(.tint) }
        }
        .frame(width: size, height: size)
        .padding(5)
        .accessibilityHidden(true)
    }
}

/// A rectangle without a trailing notch, `corner` wide: the card's tap area around the "…" menu (44 pt,
/// 20 pt clear). The notch is 84 pt high and centred vertically, or 72 pt high at the top edge
/// (`atTop`: menu inset 8 + 44 + 20).
struct CornerCutShape: Shape {
    var corner: CGFloat
    var atTop = false
    var rightToLeft = false
    static let notchHeight: CGFloat = 84
    static let topNotchHeight: CGFloat = 72

    func path(in rect: CGRect) -> Path {
        let c = min(corner, rect.width)
        let h = min(atTop ? Self.topNotchHeight : Self.notchHeight, rect.height)
        let top = atTop ? rect.minY : rect.midY - h / 2
        var path = Path()
        path.addLines([
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: top), CGPoint(x: rect.maxX - c, y: top),
            CGPoint(x: rect.maxX - c, y: top + h), CGPoint(x: rect.maxX, y: top + h),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ])
        path.closeSubpath()
        guard rightToLeft else { return path }
        return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
    }
}

#if DEBUG
#Preview("Home goal: set button") { WeeklyGoalHomeView(state: .setButton).padding() }
#Preview("Home goal: loading") { WeeklyGoalHomeView(state: .loading).padding() }
#Preview("Home goal: progress") { WeeklyGoalHomeView(state: Fixtures.goalProgress).padding() }
#Preview("Home goal: met") { WeeklyGoalHomeView(state: Fixtures.goalMet).padding() }
#Preview("Home goal: tall") {
    WeeklyGoalHomeView(state: Fixtures.goalMet, isStacked: true, fillsHeight: true).frame(width: 300, height: 430).padding()
}
#endif
