import SwiftUI

/// A goal such as "20 % less than last month", followed day after day.
struct MonthGoal: Equatable {
    /// Percent to save against last month.
    var percent: Int
    var lastMonth: Double
    var spent: Double
    /// Day of the month, and number of days in it.
    var today: Int
    var days: Int
    var projection: Double

    /// What the month may cost to meet the goal.
    var target: Double { lastMonth * (1 - Double(percent) / 100) }
    /// What it could have cost by today, spread evenly over the month.
    var allowedToDate: Double { target * Double(today) / Double(max(days, 1)) }
    var onTrack: Bool { spent <= allowedToDate }
    var projectionOK: Bool { projection <= target }
    /// Projection against last month, as a change: "−25 %".
    var projectedChange: String? { MonthReport.change(projection, before: lastMonth) }

    static let choices = [5, 10, 20, 30, 50]

    /// nil without a goal, or when last month is not fully known or cost nothing.
    /// `daily` is cost per "yyyy-MM-dd" day; `firstDay` the oldest day in the history.
    nonisolated static func make(percent: Int, daily: [String: Double], firstDay: String?, projection: Double, now: Date = Date(),
                                 calendar cal: Calendar = .current) -> MonthGoal? {
        guard percent > 0, let month = cal.dateInterval(of: .month, for: now),
              let before = cal.date(byAdding: .month, value: -1, to: month.start) else { return nil }
        let fmt = Forecast.formatter(cal)
        let first = fmt.string(from: before)
        // Last month must be known from its first day, else it would look cheaper than it was.
        guard let oldest = firstDay, oldest <= first else { return nil }
        let prev = String(first.prefix(7)), cur = String(fmt.string(from: month.start).prefix(7))
        let last = daily.filter { $0.key.hasPrefix(prev) }.values.reduce(0, +)
        guard last > 0 else { return nil }
        let spent = daily.filter { $0.key.hasPrefix(cur) }.values.reduce(0, +)
        return MonthGoal(percent: percent, lastMonth: last, spent: spent, today: cal.component(.day, from: now),
                         days: cal.range(of: .day, in: .month, for: now)?.count ?? 30, projection: max(projection, spent))
    }
}

extension Store {
    var monthGoalStatus: MonthGoal? {
        guard monthGoal > 0 else { return nil }
        let cal = Calendar.current, now = Date()
        guard let month = cal.dateInterval(of: .month, for: now),
              let before = cal.date(byAdding: .month, value: -1, to: month.start) else { return nil }
        let from = Day.string(before)
        var daily: [String: Double] = [:]
        var first: String?
        for r in records {
            if first == nil || r.day < first! { first = r.day }
            if r.day >= from { daily[r.day, default: 0] += cost(r) }
        }
        return MonthGoal.make(percent: monthGoal, daily: daily, firstDay: first, projection: monthForecast.value, now: now)
    }
}

/// Overview: where the month stands against the goal.
struct MonthGoalCard: View {
    let goal: MonthGoal
    var win: MonthWin? = nil
    var still: Double? = nil

    var body: some View {
        let ratio = goal.target > 0 ? goal.spent / goal.target : 0
        let mark = goal.target > 0 ? goal.allowedToDate / goal.target : 0
        Section_(title: tr("Objectif du mois", "Monthly goal"), trailing: tr("−\(goal.percent) % vs mois dernier", "−\(goal.percent)% vs last month")) {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                if let win { MonthWinBanner(win: win, still: still) }
                HStack(alignment: .bottom, spacing: 24) {
                    ChartStat(label: tr("Dépensé ce mois", "Spent this month"), value: money(goal.spent), big: true)
                    ChartStat(label: tr("Prévu à ce jour", "Planned to date"), value: money(goal.allowedToDate))
                    ChartStat(label: tr("Cible du mois", "Month target"), value: money(goal.target))
                    ChartStat(label: tr("Mois dernier", "Last month"), value: money(goal.lastMonth))
                    Spacer()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(EmberTokens.Colors.track)
                        Capsule().fill(goal.onTrack ? EmberTokens.Colors.accent : EmberTokens.Colors.hot).frame(width: g.size.width * min(ratio, 1))
                        Rectangle().fill(Color.primary.opacity(0.6)).frame(width: 2, height: 14)
                            .offset(x: g.size.width * min(mark, 1) - 1)
                    }
                    .frame(height: 8).frame(maxHeight: .infinity)
                }
                .frame(height: 14)
                .accessibilityHidden(true)
                Label(status, systemImage: goal.onTrack ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.callout).foregroundStyle(goal.onTrack ? EmberTokens.Colors.success : EmberTokens.Colors.warning)
                    .symbolRenderingMode(.hierarchical)
            })
        }
        .accessibilityElement(children: .combine)
    }

    var status: String {
        let gap = abs(goal.allowedToDate - goal.spent)
        let head = goal.onTrack ? tr("En avance de \(money(gap)) sur l'objectif.", "\(money(gap)) ahead of the goal.")
                                : tr("\(money(gap)) au-dessus du rythme prévu.", "\(money(gap)) over the planned pace.")
        let end = goal.projectedChange.map { tr(" À ce rythme, le mois finirait à \(money(goal.projection)) (\($0)).", " At this pace, the month would end at \(money(goal.projection)) (\($0)).") } ?? ""
        return head + end
    }
}

/// Settings: the goal against last month.
struct MonthGoalGroup: View {
    @EnvironmentObject var store: Store

    var body: some View {
        SettingsGroup(tr("Objectif du mois", "Monthly goal"), footer: tr("Comparé au total du mois dernier, suivi jour après jour dans l'aperçu. Il faut un mois dernier complet dans l'historique.", "Compared with last month's total, followed day by day in the overview. Needs a full last month in the history.")) {
            SettingsRow(symbol: "target", title: tr("Dépenser moins que le mois dernier", "Spend less than last month")) {
                Picker(tr("Dépenser moins que le mois dernier", "Spend less than last month"), selection: store.$monthGoal) {
                    Text(tr("Aucun objectif", "No goal")).tag(0)
                    ForEach(MonthGoal.choices, id: \.self) { Text("−\($0)\(Lang.percent)").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if store.monthGoal > 0 {
                if let goal = store.monthGoalStatus {
                    Text(tr("Cible : \(money(goal.target)) ce mois-ci (mois dernier : \(money(goal.lastMonth))).", "Target: \(money(goal.target)) this month (last month: \(money(goal.lastMonth)))."))
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted).padding(.horizontal, 14).padding(.vertical, 10)
                } else {
                    Text(tr("Pas encore de mois dernier complet : l'objectif s'affichera le mois prochain.", "No full last month yet: the goal will show next month."))
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted).padding(.horizontal, 14).padding(.vertical, 10)
                }
            }
        }
    }
}
