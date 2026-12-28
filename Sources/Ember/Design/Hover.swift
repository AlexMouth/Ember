import Charts
import SwiftUI

final class HoverState: ObservableObject { @Published var date: Date? }

/// Transparent layer over a chart that reports the date under the pointer.
func hoverLayer(_ proxy: ChartProxy, _ hover: HoverState) -> some View {
    GeometryReader { g in
        Rectangle().fill(Color.clear).contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    guard let pf = proxy.plotFrame else { return }
                    hover.date = proxy.value(atX: loc.x - g[pf].origin.x, as: Date.self)
                case .ended: hover.date = nil
                }
            }
    }
}

struct HoverTip: View {
    let lines: [(String, String)]
    var title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(EmberTokens.Colors.muted)
            ForEach(lines.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(lines[i].0).font(.caption2).foregroundStyle(EmberTokens.Colors.muted)
                    Spacer(minLength: 6)
                    Text(lines[i].1).font(.caption.weight(.semibold).monospacedDigit())
                }
            }
        }
        .padding(8).frame(minWidth: 130)
        .emberInk()
        .background(EmberTokens.Colors.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EmberTokens.Colors.track, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}
