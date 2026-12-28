import Charts
import SwiftUI

/// What each main project cost, week after week.
enum ProjectWeeks {
    /// Weeks shown, the current one last.
    static let weeks = 8
    /// Projects shown; the others are left out (the rankings list them all).
    static let top = 5

    struct Row: Equatable, Identifiable {
        var key: String
        var name: String
        /// Cost per week, oldest first; the last one is the week in progress.
        var costs: [Double]
        var id: String { key }
        var total: Double { costs.reduce(0, +) }
        /// Last full week.
        var lastWeek: Double { costs.count >= 2 ? costs[costs.count - 2] : 0 }
        /// The four full weeks before the last one, counted only when the project already existed.
        var usual: Double? {
            guard costs.count >= 6 else { return nil }
            let before = costs[(costs.count - 6)..<(costs.count - 2)]
            guard let first = costs.firstIndex(where: { $0 > 0 }), first < costs.count - 2 else { return nil }
            let lived = before.indices.filter { $0 >= first }
            guard !lived.isEmpty else { return nil }
            let avg = lived.reduce(0) { $0 + costs[$1] } / Double(lived.count)
            return avg > 0 ? avg : nil
        }
        /// "+30 %", "−50 %", "=" against a usual week; nil without one.
        var change: String? { usual.flatMap { MonthReport.change(lastWeek, before: $0) } }
    }

    /// Start of each week shown, oldest first.
    nonisolated static func starts(now: Date = Date(), calendar cal: Calendar = .current) -> [Date] {
        guard let current = cal.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<weeks).reversed().compactMap { cal.date(byAdding: .weekOfYear, value: -$0, to: current) }
    }

    nonisolated static func make(_ rs: [UsageRecord], cost: (UsageRecord) -> Double, name: (String) -> String,
                                 now: Date = Date(), calendar cal: Calendar = .current) -> [Row] {
        let starts = starts(now: now, calendar: cal)
        guard let first = starts.first else { return [] }
        let fmt = Forecast.formatter(cal)
        let from = fmt.string(from: first)
        let keys = starts.map(fmt.string(from:))
        var rows: [String: [Double]] = [:]
        for r in rs where r.day >= from {
            let c = cost(r)
            guard c > 0 else { continue }
            let key = r.projectKey.isEmpty ? r.project : r.projectKey
            guard !key.isEmpty, let i = keys.lastIndex(where: { $0 <= r.day }) else { continue }
            rows[key, default: Array(repeating: 0, count: starts.count)][i] += c
        }
        return rows.map { Row(key: $0.key, name: name($0.key), costs: $0.value) }
            .sorted { ($0.total, $1.name) > ($1.total, $0.name) }
            .prefix(top).map { $0 }
    }
}

extension Store {
    var projectWeeks: [ProjectWeeks.Row] {
        ProjectWeeks.make(records, cost: cost, name: projectName)
    }
}

/// One line per main project: its last eight weeks as small bars, last week and how it compares.
struct ProjectWeeksCard: View {
    let rows: [ProjectWeeks.Row]
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        let top = rows.flatMap(\.costs).max() ?? 0
        Section_(title: tr("Projets, semaine après semaine", "Projects, week by week"),
                 trailing: tr("8 dernières semaines", "Last 8 weeks"), fold: "weeks") {
            AnyView(VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(tr("Projet", "Project"))
                    Spacer()
                    Text(tr("Sem. dernière", "Last week")).frame(width: 90, alignment: .trailing)
                    Text(tr("vs habitude", "vs usual")).frame(width: 70, alignment: .trailing)
                }
                .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                ForEach(rows) { row in line(row, top: top) }
                Text(tr("Barre claire : semaine en cours. « Habitude » : moyenne des 4 semaines d'avant.", "Light bar: week in progress. “Usual”: average of the 4 weeks before."))
                    .font(.caption2).foregroundStyle(EmberTokens.Colors.faint)
            })
        }
    }

    func line(_ row: ProjectWeeks.Row, top: Double) -> some View {
        HStack(spacing: 12) {
            Text(row.name).lineLimit(1).truncationMode(.middle).frame(minWidth: 80, maxWidth: 200, alignment: .leading)
                .help(row.name)
            bars(row, top: top).frame(maxWidth: .infinity)
            Text(money(row.lastWeek)).monospacedDigit().frame(width: 90, alignment: .trailing)
            Text(row.change ?? "—").monospacedDigit().frame(width: 70, alignment: .trailing)
                .foregroundStyle(tint(row))
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(tr("Semaine dernière \(money(row.lastWeek))", "Last week \(money(row.lastWeek))") + (row.change.map { ", \($0)" } ?? ""))
    }

    /// Red when a project costs clearly more than usual, green when clearly less.
    func tint(_ row: ProjectWeeks.Row) -> Color {
        guard let usual = row.usual else { return EmberTokens.Colors.muted }
        let r = row.lastWeek / usual
        return r >= 1.25 ? EmberTokens.Colors.danger : r <= 0.75 ? EmberTokens.Colors.success : EmberTokens.Colors.muted
    }

    func bars(_ row: ProjectWeeks.Row, top: Double) -> some View {
        let starts = ProjectWeeks.starts()
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(row.costs.indices, id: \.self) { i in
                let c = row.costs[i], current = i == row.costs.count - 1
                Group {
                    if c > 0 {
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                            .fill(tint.opacity(current ? 0.45 : 1))
                            .frame(height: max(2, 22 * c / max(top, 0.01)))
                    } else {
                        Rectangle().fill(EmberTokens.Colors.track).frame(height: 1)
                    }
                }
                .frame(maxWidth: 14).frame(height: 22, alignment: .bottom)
                .help(starts.indices.contains(i)
                      ? tr("Semaine du ", "Week of ") + starts[i].formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)) + " : " + money(c)
                      : money(c))
            }
        }
    }
}
