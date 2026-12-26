import Foundation

/// End-of-month spend: a likely value and a range around it.
struct MonthForecast: Equatable, Sendable {
    var value: Double
    var low: Double
    var high: Double
    /// False when there was too little history: `value` is then a plain linear projection and the range is empty.
    var byWeekday: Bool

    var hasRange: Bool { byWeekday && high - low >= 0.005 }
}

/// Projects the month from what each day of the week usually costs, so a weekend without work or a few
/// heavy days weigh less than in a straight extrapolation of the month so far.
enum Forecast {
    /// Days of history looked at, before today.
    static let window = 56
    /// Below this many days of history, the weekly pattern is not known well enough.
    static let minDays = 14

    /// `spent`: this month so far, today included. `daily`: cost per day ("yyyy-MM-dd" in `calendar`'s time zone),
    /// at least for the `window` days before today; other days are ignored.
    nonisolated static func month(spent: Double, daily: [String: Double], now: Date = Date(),
                                  calendar cal: Calendar = .current) -> MonthForecast {
        let linear = MonthForecast(value: Store.projection(spent, now: now, calendar: cal), low: 0, high: 0, byWeekday: false)
        let today = cal.startOfDay(for: now)
        guard let month = cal.dateInterval(of: .month, for: now),
              let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return linear }
        let fmt = formatter(cal)

        // History: the days before today, from the first one with any spend (a new user has no idle past).
        var history: [(weekday: Int, cost: Double)] = []
        for back in stride(from: window, through: 1, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -back, to: today) else { continue }
            let c = daily[fmt.string(from: d)] ?? 0
            if history.isEmpty && c <= 0 { continue }
            history.append((cal.component(.weekday, from: d), c))
        }
        guard history.count >= minDays else { return linear }

        var sum = [Double](repeating: 0, count: 8), count = [Double](repeating: 0, count: 8)
        for h in history { sum[h.weekday] += h.cost; count[h.weekday] += 1 }
        let mean = (0...7).map { count[$0] > 0 ? sum[$0] / count[$0] : 0 }

        // Rest of today, then each day left in the month.
        let dayLength = tomorrow.timeIntervalSince(today)
        let todayLeft = max(0, min(1, tomorrow.timeIntervalSince(now) / dayLength))
        var rest = mean[cal.component(.weekday, from: now)] * todayLeft
        var d = tomorrow
        while d < month.end {
            rest += mean[cal.component(.weekday, from: d)]
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        let value = spent + rest

        // Range: how far whole past weeks strayed from the usual week (middle half of them).
        let usualWeek = mean[1...7].reduce(0, +)
        guard usualWeek > 0 else { return MonthForecast(value: value, low: value, high: value, byWeekday: true) }
        var ratios: [Double] = []
        var end = history.count
        while end - 7 >= 0 {
            ratios.append(history[(end - 7)..<end].reduce(0) { $0 + $1.cost } / usualWeek)
            end -= 7
        }
        ratios.sort()
        let low = spent + rest * quantile(ratios, 0.25), high = spent + rest * quantile(ratios, 0.75)
        return MonthForecast(value: value, low: min(low, value), high: max(high, value), byWeekday: true)
    }

    /// Linear interpolation between the closest ranks of a sorted list.
    nonisolated static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        guard !sorted.isEmpty else { return 1 }
        let pos = q * Double(sorted.count - 1)
        let i = Int(pos.rounded(.down))
        guard i + 1 < sorted.count else { return sorted[sorted.count - 1] }
        return sorted[i] + (sorted[i + 1] - sorted[i]) * (pos - Double(i))
    }

    /// Day keys in the calendar's own time zone (the records use the same format).
    nonisolated static func formatter(_ cal: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = cal.timeZone
        return f
    }

    /// Cost per day of the records from `window` days before today on.
    static func daily(_ rs: [UsageRecord], cost: (UsageRecord) -> Double, now: Date = Date(), calendar cal: Calendar = .current) -> [String: Double] {
        let start = cal.date(byAdding: .day, value: -window, to: cal.startOfDay(for: now)) ?? now
        let from = formatter(cal).string(from: start)
        var out: [String: Double] = [:]
        for r in rs where r.day >= from { out[r.day, default: 0] += cost(r) }
        return out
    }
}
