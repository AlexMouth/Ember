import SwiftUI

/// One sentence at the top of the home page: the month so far, compared with last month at the same date,
/// then where the month should end against the budget.
enum HomeSummary {
    static func sentence(month: Double, lastMonth: Double?, projection: Double, budget: Double) -> String {
        var out = tr("Ce mois-ci : ", "This month: ") + money(month)
        if let lastMonth, lastMonth > 0, month > 0 {
            let change = (month - lastMonth) / lastMonth
            let times = Int((month / lastMonth).rounded())
            let points = Int((abs(change) * 100).rounded())
            let share = "\(points)" + Lang.percent
            if points < 3 {
                out += tr(", comme le mois dernier à la même date", ", about the same as last month at this date")
            } else if change < 0 {
                out += tr(", \(share) de moins que le mois dernier à la même date", ", \(share) less than last month at this date")
            } else if change >= 2 {  // "988 % more" is hard to picture
                out += tr(", \(times) fois plus que le mois dernier à la même date", ", \(times) times last month at this date")
            } else {
                out += tr(", \(share) de plus que le mois dernier à la même date", ", \(share) more than last month at this date")
            }
        }
        out += ". "
        if budget > 0 {
            out += projection <= budget
                ? tr("Au rythme actuel, tu restes dans ton budget (\(money(budget))).", "At the current pace, you stay within your budget (\(money(budget))).")
                : tr("Au rythme actuel, tu dépasserais ton budget de \(money(projection - budget)).", "At the current pace, you would go \(money(projection - budget)) over budget.")
        } else if projection > month {
            out += tr("Fin de mois prévue vers \(money(projection)).", "Month end expected around \(money(projection)).")
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Spend of the previous month from its 1st to the same day number (cut at its last day).
    static func lastMonthSoFar(_ records: [UsageRecord], now: Date = Date(), cost: (UsageRecord) -> Double) -> Double? {
        let cal = Calendar.current
        guard let start = cal.date(byAdding: .month, value: -1, to: cal.startOfMonth(now)),
              let days = cal.range(of: .day, in: .month, for: start)?.count else { return nil }
        let day = min(cal.component(.day, from: now), days)
        guard let end = cal.date(byAdding: .day, value: day - 1, to: start) else { return nil }
        let from = Day.string(start), to = Day.string(end)
        // Without usage before that month, the comparison would show a false rise.
        guard records.contains(where: { $0.day < from }) || records.contains(where: { $0.day >= from && $0.day <= to }) else { return nil }
        return records.lazy.filter { $0.day >= from && $0.day <= to }.reduce(0) { $0 + cost($1) }
    }
}

struct HomeSummaryLine: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.medium)).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
