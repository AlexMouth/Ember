import Foundation

/// A run of good days: the one going on now, and the longest one.
struct Streak: Equatable {
    /// Good days in a row, ending today (today counts while it stays good).
    var current: Int
    /// Longest run among the finished days: a badge is won only on a full day.
    var best: Int
}

struct RewardBadge: Identifiable, Equatable {
    enum Family: String { case quiet, budget, month }
    var id: String
    var family: Family
    var goal: Int
    var title: String
    var symbol: String
    /// Where its family stands now, against `goal`.
    var progress: Int
    var earned: Bool
}

enum Rewards {
    static let quietTiers = [3, 7, 30]
    static let budgetTiers = [7, 14, 30]
    static let monthTiers = [1, 3, 6]

    /// Walks every day from the first one of the history to today.
    nonisolated static func streak(daily: [String: Double], firstDay: String?, now: Date = Date(), calendar cal: Calendar = .current,
                                   ok: (_ day: Date, _ cost: Double) -> Bool) -> Streak {
        let fmt = Forecast.formatter(cal)
        guard let firstDay, var d = fmt.date(from: firstDay) else { return Streak(current: 0, best: 0) }
        let today = cal.startOfDay(for: now)
        var run = 0, best = 0
        while d <= today {
            let good = ok(d, daily[fmt.string(from: d)] ?? 0)
            run = good ? run + 1 : 0
            if d < today { best = max(best, run) }
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        return Streak(current: run, best: best)
    }

    /// Days without AI in a row.
    nonisolated static func quiet(daily: [String: Double], firstDay: String?, now: Date = Date(), calendar cal: Calendar = .current) -> Streak {
        streak(daily: daily, firstDay: firstDay, now: now, calendar: cal) { _, cost in cost < QuietDays.threshold }
    }

    /// Days in a row under the budget's share of a day (the month's budget split evenly over its days).
    nonisolated static func underBudget(daily: [String: Double], firstDay: String?, budget: Double, now: Date = Date(),
                                        calendar cal: Calendar = .current) -> Streak {
        guard budget > 0 else { return Streak(current: 0, best: 0) }
        return streak(daily: daily, firstDay: firstDay, now: now, calendar: cal) { day, cost in
            let days = cal.range(of: .day, in: .month, for: day)?.count ?? 30
            return cost <= budget / Double(days)
        }
    }

    /// Finished months ("yyyy-MM") that cost at least `percent` % less than the month before,
    /// when that month before is known from its first day.
    nonisolated static func keptMonths(daily: [String: Double], firstDay: String?, percent: Int, now: Date = Date(),
                                       calendar cal: Calendar = .current) -> [String] {
        let fmt = Forecast.formatter(cal)
        guard percent > 0, let firstDay, let first = fmt.date(from: firstDay),
              let current = cal.dateInterval(of: .month, for: now)?.start else { return [] }
        var totals: [String: Double] = [:]
        for (k, v) in daily { totals[String(k.prefix(7)), default: 0] += v }
        var kept: [String] = []
        // The first month that can be judged is the one after the first fully known month.
        guard let firstMonth = cal.dateInterval(of: .month, for: first)?.start else { return [] }
        var before = cal.isDate(first, equalTo: firstMonth, toGranularity: .day) ? firstMonth
                   : cal.date(byAdding: .month, value: 1, to: firstMonth) ?? firstMonth
        while let month = cal.date(byAdding: .month, value: 1, to: before), month < current {
            let b = String(fmt.string(from: before).prefix(7)), m = String(fmt.string(from: month).prefix(7))
            let prev = totals[b] ?? 0
            if prev > 0, (totals[m] ?? 0) <= prev * (1 - Double(percent) / 100) { kept.append(m) }
            before = month
        }
        return kept
    }

    /// The first check only records what is already won (marked by "_start"): nothing is announced then.
    nonisolated static func firstSeen(_ ids: [String], seen: [String: Double], now: Double) -> (seen: [String: Double], fresh: [String]) {
        let first = seen["_start"] == nil
        var s = seen
        if first { s["_start"] = now }
        var fresh: [String] = []
        for id in ids where s[id] == nil {
            s[id] = first ? 0 : now
            if !first { fresh.append(id) }
        }
        return (s, fresh)
    }

    nonisolated static func badges(quiet: Streak, budget: Streak?, keptMonths: Int?) -> [RewardBadge] {
        var list = quietTiers.enumerated().map { i, n in
            RewardBadge(id: "quiet-\(n)", family: .quiet, goal: n, title: tr("\(n) jours sans IA", "\(n) days without AI"),
                  symbol: ["moon.zzz.fill", "leaf.fill", "tree.fill"][i], progress: quiet.current, earned: quiet.best >= n)
        }
        if let budget {
            list += budgetTiers.enumerated().map { i, n in
                RewardBadge(id: "budget-\(n)", family: .budget, goal: n,
                      title: n == 7 ? tr("Une semaine sous le budget", "A week under budget") : tr("\(n) jours sous le budget", "\(n) days under budget"),
                      symbol: ["checkmark.seal.fill", "shield.lefthalf.filled", "crown.fill"][i], progress: budget.current, earned: budget.best >= n)
            }
        }
        if let keptMonths {
            list += monthTiers.enumerated().map { i, n in
                RewardBadge(id: "month-\(n)", family: .month, goal: n,
                      title: n == 1 ? tr("Mois réussi", "Month won") : tr("\(n) mois réussis", "\(n) months won"),
                      symbol: ["flame.fill", "star.circle.fill", "trophy.fill"][i], progress: keptMonths, earned: keptMonths >= n)
            }
        }
        return list
    }

    /// The first badge of a family still to win; nil when they are all won.
    nonisolated static func next(_ family: [RewardBadge]) -> RewardBadge? {
        family.filter { !$0.earned }.min { $0.goal < $1.goal }
    }
}

/// Last month met the goal: shown in the goal card during the first week of the new month.
struct MonthWin: Equatable {
    var month: String  // "yyyy-MM"
}

extension Store {
    struct RewardsState: Equatable {
        var quiet: Streak
        var budget: Streak?
        var kept: [String]
        var badges: [RewardBadge]
    }

    /// nil until the history covers `QuietDays.minHistory` days, like the quiet days card.
    var rewards: RewardsState? {
        let h = dailyHistory()
        guard let first = h.first, let start = Day.date(first),
              let days = Calendar.current.dateComponents([.day], from: start, to: Date()).day,
              days >= QuietDays.minHistory - 1 else { return nil }
        let quiet = Rewards.quiet(daily: h.daily, firstDay: first)
        let budget = monthlyBudget > 0 ? Rewards.underBudget(daily: h.daily, firstDay: first, budget: monthlyBudget) : nil
        let kept = monthGoal > 0 ? Rewards.keptMonths(daily: h.daily, firstDay: first, percent: monthGoal) : []
        return RewardsState(quiet: quiet, budget: budget, kept: kept,
                            badges: Rewards.badges(quiet: quiet, budget: budget, keptMonths: monthGoal > 0 ? kept.count : nil))
    }

    /// Last month, when it met the goal and the new month is less than a week old.
    func monthWin(_ r: RewardsState?, goal: MonthGoal?, now: Date = Date()) -> MonthWin? {
        let cal = Calendar.current
        guard cal.component(.day, from: now) <= 7, let r, goal != nil,
              let last = cal.date(byAdding: .month, value: -1, to: now) else { return nil }
        let key = String(Forecast.formatter(cal).string(from: last).prefix(7))
        guard r.kept.last == key else { return nil }
        return MonthWin(month: key)
    }

    private var earnedSeen: [String: Double] {
        get { (try? JSONDecoder().decode([String: Double].self, from: Data(badgesEarned.utf8))) ?? [:] }
        set { badgesEarned = (try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    }

    /// When a badge was won (nil when it was already there before badges existed).
    func earnedDate(_ id: String) -> Date? {
        guard let t = earnedSeen[id], t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Tells once about each badge won and each month that met the goal.
    func checkRewards() {
        guard !SnapshotMode.on, let r = rewards else { return }
        let ids = r.badges.filter(\.earned).map(\.id) + r.kept.map { "kept-" + $0 }
        let (seen, fresh) = Rewards.firstSeen(ids, seen: earnedSeen, now: Date().timeIntervalSince1970)
        if seen != earnedSeen { earnedSeen = seen }
        for id in fresh {
            if id.hasPrefix("kept-") {
                let month = Day.date(String(id.dropFirst(5)) + "-01").map { monthName($0) } ?? ""
                alert(Notice(title: tr("Ember — mois réussi ✨", "Ember — month won ✨"),
                             body: tr("Objectif tenu en \(month) : −\(monthGoal) % ou mieux par rapport au mois d'avant.", "Goal met in \(month): −\(monthGoal)% or better against the month before."),
                             id: "reward-" + id)) {}
            } else if let b = r.badges.first(where: { $0.id == id }) {
                alert(Notice(title: tr("Ember — badge gagné", "Ember — badge won"), body: b.title, id: "reward-" + id)) {}
            }
        }
    }
}
