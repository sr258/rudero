import SwiftUI

/// Its subviews in one row when their ideal (one line) widths fit the offered width, else stacked
/// and centred. A `Layout` instead of a nested `ViewThatFits`: a `ViewThatFits` inside the
/// candidates of another one multiplied the measuring passes and overflowed the 1 MB main-thread
/// stack of a device (S09d Home, S09e F1/F2). The decision is `fitsInOneLine`, a pure function.
struct OneLineOrStacked: Layout {
    var spacing: CGFloat = 10
    var stackedSpacing: CGFloat = 4
    /// Align to the leading edge instead of centring.
    var leading = false

    /// Whether items of these `widths` fit one row of `available` points with `spacing` between them.
    static func fitsInOneLine(widths: [CGFloat], spacing: CGFloat, available: CGFloat) -> Bool {
        widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)) <= available
    }

    /// Subviews that show something: an empty `HStack` of no buttons must not add a gap.
    private func shown(_ subviews: LayoutSubviews) -> [LayoutSubview] {
        subviews.filter { $0.sizeThatFits(.unspecified) != .zero }
    }

    private func isRow(_ subviews: [LayoutSubview], width: CGFloat?) -> Bool {
        guard let width, width.isFinite else { return true }
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        return Self.fitsInOneLine(widths: widths, spacing: spacing, available: width)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let subviews = shown(subviews)
        guard !subviews.isEmpty else { return .zero }
        if isRow(subviews, width: proposal.width) {
            let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
            return CGSize(width: sizes.map(\.width).reduce(0, +) + spacing * CGFloat(sizes.count - 1),
                          height: sizes.map(\.height).max() ?? 0)
        }
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        return CGSize(width: sizes.map(\.width).max() ?? 0,
                      height: sizes.map(\.height).reduce(0, +) + stackedSpacing * CGFloat(sizes.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let subviews = shown(subviews)
        guard !subviews.isEmpty else { return }
        if isRow(subviews, width: bounds.width) {
            let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
            let total = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(sizes.count - 1)
            var x = leading ? bounds.minX : bounds.midX - total / 2
            for (subview, size) in zip(subviews, sizes) {
                subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        } else {
            var y = bounds.minY
            for subview in subviews {
                let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subview.place(at: CGPoint(x: leading ? bounds.minX : bounds.midX, y: y),
                              anchor: leading ? .topLeading : .top,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
                y += size.height + stackedSpacing
            }
        }
    }
}
