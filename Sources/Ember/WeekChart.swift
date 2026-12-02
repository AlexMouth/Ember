import SwiftUI

extension Store {
    /// Spend of each of the last 7 local days, today last. A day without usage counts as zero.
    func week(now: Date = Date()) -> [(date: Date, cost: Double)] {
        let days = (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
        guard let first = days.first else { return [] }
        var costs: [String: Double] = [:]
        for r in filtered(UsageFilter(from: Day.string(first))) { costs[r.day, default: 0] += cost(r) }
        return days.map { ($0, costs[Day.string($0)] ?? 0) }
    }
}

/// The last 7 days as small bars, today last. The title gives the total or, under the pointer, the spend of one day:
/// a floating bubble could be cut by the edges of the popover.
struct WeekChart: View {
    let days: [(date: Date, cost: Double)]
    @StateObject private var hover = WeekHover()

    static let height: CGFloat = 36

    var body: some View {
        let total = days.reduce(0) { $0 + $1.cost }
        let top = days.map(\.cost).max() ?? 0
        let day = hover.index.flatMap { days.indices.contains($0) ? days[$0] : nil }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.map { Self.name($0.date) } ?? tr("7 derniers jours", "Last 7 days")).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(money(day?.cost ?? total)).monospacedDigit()
            }
            .font(.caption)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("7 derniers jours", "Last 7 days")).accessibilityValue(money(total))
            HStack(spacing: 0) {
                ForEach(days.indices, id: \.self) { i in column(i, top: top) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Dépense par jour", "Spend per day"))
        .onDisappear { hover.index = nil }  // closing the popover may not end the hover
    }

    /// The whole column reacts to the pointer, not only its bar.
    private func column(_ i: Int, top: Double) -> some View {
        let d = days[i], today = i == days.count - 1
        return VStack(spacing: 4) {
            Group {
                if d.cost > 0 {
                    UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                        .fill(.orange).frame(width: 24, height: Self.barHeight(d.cost, top: top))
                        .opacity(hover.index == nil || hover.index == i ? 1 : 0.4)
                } else {
                    Rectangle().fill(Color.primary.opacity(0.2)).frame(width: 24, height: 1)
                }
            }
            .frame(height: Self.height, alignment: .bottom)
            Text(today ? tr("auj.", "today") : d.date.formatted(Date.FormatStyle(locale: Lang.locale).weekday(.abbreviated)))
                .font(.caption2.weight(today ? .semibold : .regular))
                .foregroundStyle(today || hover.index == i ? .primary : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hover.index = i } else if hover.index == i { hover.index = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(today ? tr("Aujourd'hui", "Today") : Self.name(d.date))
        .accessibilityValue(money(d.cost))
    }

    /// A small spend stays visible next to a large one.
    static func barHeight(_ cost: Double, top: Double) -> CGFloat {
        top > 0 ? max(2, height * cost / top) : 0
    }

    private static func name(_ d: Date) -> String {
        d.formatted(Date.FormatStyle(locale: Lang.locale).weekday(.wide).day().month(.wide)).capitalizedFirst
    }
}

final class WeekHover: ObservableObject {
    @Published var index: Int?
}
