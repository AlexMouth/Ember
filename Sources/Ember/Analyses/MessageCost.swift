import SwiftUI

/// What one exchange costs on average, AI by AI, and how that moves week after week.
enum MessageCost {
    struct Row: Equatable, Identifiable {
        var key: String
        var name: String
        /// Average over the selected data.
        var average: Double
        var messages: Int
        /// Average cost per message each week, oldest first, the week in progress last; nil without messages.
        var weeks: [Double?]
        var id: String { key }
        var lastWeek: Double? { weeks.count >= 2 ? weeks[weeks.count - 2] : nil }
        /// Average of the four full weeks before the last one that had messages.
        var usual: Double? {
            guard weeks.count >= 6 else { return nil }
            let before = weeks[(weeks.count - 6)..<(weeks.count - 2)].compactMap { $0 }
            guard !before.isEmpty else { return nil }
            return before.reduce(0, +) / Double(before.count)
        }
        var change: String? {
            guard let last = lastWeek, let usual else { return nil }
            return MonthReport.change(last, before: usual)
        }
    }

    /// `selected` gives the averages, `all` the weekly trend.
    nonisolated static func make(selected: [UsageRecord], all: [UsageRecord], cost: (UsageRecord) -> Double,
                                 name: (String) -> String, now: Date = Date(), calendar cal: Calendar = .current) -> [Row] {
        var avg: [String: (cost: Double, messages: Int)] = [:]
        for r in selected where r.messages > 0 {
            avg[r.provider, default: (0, 0)].cost += cost(r)
            avg[r.provider]!.messages += r.messages
        }
        let starts = ProjectWeeks.starts(now: now, calendar: cal)
        let fmt = Forecast.formatter(cal)
        let keys = starts.map(fmt.string(from:))
        var weekly: [String: [(cost: Double, messages: Int)]] = [:]
        if let from = keys.first {
            for r in all where r.messages > 0 && r.day >= from && avg[r.provider] != nil {
                guard let i = keys.lastIndex(where: { $0 <= r.day }) else { continue }
                weekly[r.provider, default: Array(repeating: (0, 0), count: keys.count)][i].cost += cost(r)
                weekly[r.provider]![i].messages += r.messages
            }
        }
        return avg.compactMap { key, v in
            guard v.messages > 0, v.cost > 0 else { return nil }
            let weeks = (weekly[key] ?? Array(repeating: (0, 0), count: keys.count))
                .map { $0.messages > 0 ? $0.cost / Double($0.messages) : nil }
            return Row(key: key, name: name(key), average: v.cost / Double(v.messages), messages: v.messages, weeks: weeks)
        }
        .sorted { ($0.average, $1.name) > ($1.average, $0.name) }
    }
}

extension Store {
    func messageCosts(_ rs: [UsageRecord]) -> [MessageCost.Row] {
        MessageCost.make(selected: rs, all: records, cost: cost, name: providerName)
    }
}

/// One line per AI: the average cost of an exchange, its last eight weeks and how last week compares.
struct MessageCostCard: View {
    let rows: [MessageCost.Row]
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        Section_(title: tr("Coût moyen par message", "Average cost per message"),
                 trailing: tr("8 dernières semaines", "Last 8 weeks"), fold: "messages") {
            AnyView(VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("IA", "AI"))
                    Spacer()
                    Text(tr("Moyenne", "Average")).frame(width: 80, alignment: .trailing)
                    Text(tr("vs habitude", "vs usual")).frame(width: 70, alignment: .trailing)
                }
                .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                ForEach(rows) { row in line(row) }
                Text(tr("Moyenne sur la période choisie. Barres : coût par message chaque semaine, la claire est en cours.", "Average over the selected period. Bars: cost per message each week, the light one is in progress."))
                    .font(.caption2).foregroundStyle(EmberTokens.Colors.faint)
            })
        }
    }

    func line(_ row: MessageCost.Row) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).lineLimit(1)
                Text(tr("\(row.messages) messages", "\(row.messages) messages")).font(.caption2).foregroundStyle(EmberTokens.Colors.muted)
            }
            .frame(minWidth: 80, maxWidth: 160, alignment: .leading)
            bars(row).frame(maxWidth: .infinity)
            Text(cents(row.average)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Text(row.change ?? "—").monospacedDigit().frame(width: 70, alignment: .trailing)
                .foregroundStyle(color(row))
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(tr("\(cents(row.average)) par message", "\(cents(row.average)) per message") + (row.change.map { ", \($0)" } ?? ""))
    }

    /// Red when an exchange costs clearly more than usual, green when clearly less.
    func color(_ row: MessageCost.Row) -> Color {
        guard let last = row.lastWeek, let usual = row.usual, usual > 0 else { return EmberTokens.Colors.muted }
        let r = last / usual
        return r >= 1.25 ? EmberTokens.Colors.danger : r <= 0.75 ? EmberTokens.Colors.success : EmberTokens.Colors.muted
    }

    func bars(_ row: MessageCost.Row) -> some View {
        let top = row.weeks.compactMap { $0 }.max() ?? 0
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(row.weeks.indices, id: \.self) { i in
                let v = row.weeks[i] ?? 0, current = i == row.weeks.count - 1
                Group {
                    if v > 0 {
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                            .fill(tint.opacity(current ? 0.45 : 1))
                            .frame(height: max(2, 22 * v / max(top, 0.0001)))
                    } else {
                        Rectangle().fill(EmberTokens.Colors.track).frame(height: 1)
                    }
                }
                .frame(maxWidth: 14).frame(height: 22, alignment: .bottom)
                .help(cents(v))
            }
        }
    }
}

/// Small amounts keep a third decimal: "0,042 $" rather than "0,04 $".
func cents(_ v: Double) -> String {
    Currency.current.shown(v) >= 1 || Discreet.hides ? money(v) : amount(v, digits: 3)
}
