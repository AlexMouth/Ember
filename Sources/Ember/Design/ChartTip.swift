import Charts
import SwiftUI

/// Where the tooltip of a chart goes: right of the pointer, left of it near the right edge, never outside the chart.
enum TipPlacement {
    static let gap: CGFloat = 14

    /// `followsY` is off when motion is reduced: the tip then stays at the top.
    static func origin(pointer: CGPoint, tip: CGSize, in area: CGSize, followsY: Bool = true) -> CGPoint {
        var x = pointer.x + gap
        if x + tip.width > area.width { x = pointer.x - gap - tip.width }
        let y = followsY ? pointer.y - tip.height / 2 : 0
        return CGPoint(x: min(max(0, x), max(0, area.width - tip.width)),
                       y: min(max(0, y), max(0, area.height - tip.height)))
    }
}

/// Places its only child next to the pointer.
private struct TipLayout: Layout {
    let pointer: CGPoint
    let followsY: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for s in subviews {
            let o = TipPlacement.origin(pointer: pointer, tip: s.sizeThatFits(.unspecified), in: bounds.size, followsY: followsY)
            s.place(at: CGPoint(x: bounds.minX + o.x, y: bounds.minY + o.y), proposal: .unspecified)
        }
    }
}

private final class PointerState: ObservableObject { @Published var location: CGPoint? }

/// Layer over a chart: finds what is under the pointer and keeps the tooltip beside it.
/// The pointer lives here and `picked` only changes from one bar to the next, so the chart itself is not redrawn at each move.
struct ChartTipLayer<X: Plottable & Equatable>: View {
    let proxy: ChartProxy
    @Binding var picked: X?
    /// Turns the raw value under the pointer into the bar or the day it belongs to; nil when there is nothing there.
    let snap: (X) -> X?
    let tip: (X) -> HoverTip?
    @StateObject private var pointer = PointerState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            Rectangle().fill(Color.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        guard let pf = proxy.plotFrame else { return }
                        let raw: X? = proxy.value(atX: loc.x - g[pf].origin.x)
                        let next = raw.flatMap(snap)
                        pointer.location = loc
                        if next != picked { picked = next }
                    case .ended:
                        pointer.location = nil
                        if picked != nil { picked = nil }
                    }
                }
            if let at = pointer.location, let p = picked, let t = tip(p) {
                TipLayout(pointer: at, followsY: !reduceMotion) { t }
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
