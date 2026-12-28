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

/// Today's spend beside the last 7 days as small bars, today last. Under the pointer, a bar puts its own day in the place
/// of today: a floating bubble could be cut by the edges of the popover.
struct WeekChart: View {
    let days: [(date: Date, cost: Double)]
    /// The cost of a usual day, drawn as a dashed line; nil without enough history.
    var usual: Double? = nil
    /// Today's spend, nil to show the total of the week instead.
    var today: Double? = nil
    var bars = true
    /// Beside today's figure: "2× d'habitude".
    var note: String? = nil
    var alarm = false
    @StateObject private var hover = WeekHover()

    static let height: CGFloat = 46

    var body: some View {
        let total = days.reduce(0) { $0 + $1.cost }
        let top = max(days.map(\.cost).max() ?? 0, usual ?? 0)
        let day = hover.index.flatMap { days.indices.contains($0) ? days[$0] : nil }
        let shown = day?.cost ?? today ?? total
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(day.map { Self.name($0.date) } ?? (today == nil ? tr("7 derniers jours", "Last 7 days") : tr("Aujourd'hui", "Today")))
                    .font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).minimumScaleFactor(0.8)
                Text(money(shown)).font(.ember(24)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .rollingNumber(money(shown), amount: shown)
                if let note, day == nil, today != nil {
                    Text(note).font(.caption.weight(alarm ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(alarm ? EmberTokens.Colors.danger : EmberTokens.Colors.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(usual.map { tr("Journée habituelle : \(money($0)), la médiane de tes jours avec dépense.",
                                 "Usual day: \(money($0)), the median of your days with spend.") } ?? "")
            .accessibilityElement(children: .combine)
            if bars {
                HStack(spacing: 0) {
                    ForEach(days.indices, id: \.self) { i in column(i, top: top) }
                }
                .frame(width: 154)
                .overlay(alignment: .top) {
                    if let usual, usual > 0 {
                        UsualLine().stroke(EmberTokens.Colors.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .frame(height: 1)
                            .offset(y: Self.height - Self.barHeight(usual, top: top))
                            .allowsHitTesting(false)
                            .accessibilityLabel(tr("Journée habituelle", "Usual day")).accessibilityValue(money(usual))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(tr("Dépense par jour", "Spend per day"))
            }
        }
        .onDisappear { hover.index = nil }  // closing the popover may not end the hover
    }

    /// The whole column reacts to the pointer, not only its bar.
    private func column(_ i: Int, top: Double) -> some View {
        let d = days[i], today = i == days.count - 1
        return ZStack(alignment: .bottom) {
            Color.clear
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(today || hover.index == i ? EmberTokens.Colors.accent : EmberTokens.Colors.quiet.opacity(0.6))
                .frame(width: 14, height: max(4, Self.barHeight(d.cost, top: top)))
        }
        .frame(maxWidth: .infinity).frame(height: Self.height)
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

/// A horizontal line across its frame.
struct UsualLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

final class WeekHover: ObservableObject {
    @Published var index: Int?
}
