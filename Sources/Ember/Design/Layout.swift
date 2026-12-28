import SwiftUI

let pagePadding: CGFloat = 20
let gridSpacing: CGFloat = EmberTokens.sectionSpacing

/// Cards side by side, each with its share of the width and all of the same height; one under the other when there is
/// not enough room.
struct SplitRow: Layout {
    /// Share of each card; the last ones are dropped when a card is missing.
    var shares: [CGFloat]
    /// Below this width, the cards are stacked.
    var breakpoint: CGFloat = 720
    var spacing: CGFloat = gridSpacing

    /// Width of each card, or nil when they are stacked.
    static func widths(shares: [CGFloat], count: Int, total: CGFloat, breakpoint: CGFloat, spacing: CGFloat) -> [CGFloat]? {
        guard count > 1, total >= breakpoint else { return nil }
        let used = (0..<count).map { $0 < shares.count ? shares[$0] : 1 }
        let room = total - spacing * CGFloat(count - 1), sum = used.reduce(0, +)
        return used.map { room * $0 / sum }
    }

    private func heights(_ subviews: Subviews, width: CGFloat) -> (widths: [CGFloat]?, heights: [CGFloat]) {
        let w = Self.widths(shares: shares, count: subviews.count, total: width, breakpoint: breakpoint, spacing: spacing)
        return (w, subviews.indices.map { subviews[$0].sizeThatFits(ProposedViewSize(width: w?[$0] ?? width, height: nil)).height })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width.map { $0.isFinite ? $0 : 1000 } ?? 1000
        let (w, h) = heights(subviews, width: width)
        return CGSize(width: width, height: w == nil ? h.reduce(0, +) + spacing * CGFloat(h.count - 1) : h.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (w, h) = heights(subviews, width: bounds.width)
        var x = bounds.minX, y = bounds.minY
        for i in subviews.indices {
            if let w {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w[i], height: bounds.height))
                x += w[i] + spacing
            } else {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: bounds.width, height: h[i]))
                y += h[i] + spacing
            }
        }
    }
}
