import SwiftUI

// MARK: - Model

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
}

/// Last month met the goal: shown in the goal card during the first week of the new month.
struct MonthWin: Equatable {
    var month: String  // "yyyy-MM"
}

// MARK: - Store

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

func shortDay(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(Lang.locale)) }

func monthName(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Lang.locale
    f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
    return f.string(from: d)
}

// MARK: - Views

/// Overview: the badges won and the next ones.
struct RewardsCard: View {
    @EnvironmentObject var store: Store
    let state: Store.RewardsState

    var body: some View {
        let won = state.badges.filter(\.earned).count
        Section_(title: tr("Badges", "Badges"), trailing: tr("\(won) gagné\(won > 1 ? "s" : "") sur \(state.badges.count)", "\(won) won of \(state.badges.count)")) {
            AnyView(VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    streakLine(tr("sans IA d'affilée", "without AI in a row"), state.quiet.current, "moon.zzz.fill", .teal)
                    if let b = state.budget { streakLine(tr("sous le budget d'affilée", "under budget in a row"), b.current, "checkmark.seal.fill", .blue) }
                    if state.badges.contains(where: { $0.family == .month }) { streakLine(tr("réussi\(state.kept.count > 1 ? "s" : "")", "won"), state.kept.count, "flame.fill", .orange, unit: tr("mois", "months")) }
                    Spacer()
                }
                VStack(spacing: 14) {
                    ForEach([RewardBadge.Family.quiet, .budget, .month], id: \.self) { family in
                        let row = state.badges.filter { $0.family == family }
                        if !row.isEmpty {
                            HStack(alignment: .top, spacing: 10) {
                                ForEach(row) { RewardBadgeView(badge: $0, date: store.earnedDate($0.id)) }
                            }
                        }
                    }
                }
            })
        }
    }

    private func streakLine(_ label: String, _ n: Int, _ symbol: String, _ tint: Color, unit: String? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint).symbolRenderingMode(.hierarchical)
            Text("\(n) \(unit ?? tr(n > 1 ? "jours" : "jour", n > 1 ? "days" : "day"))").font(.callout.weight(.semibold)).monospacedDigit()
            Text(label).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct RewardBadgeView: View {
    let badge: RewardBadge
    let date: Date?

    var tint: Color {
        switch badge.family { case .quiet: .teal; case .budget: .blue; case .month: .orange }
    }

    var body: some View {
        let f = min(Double(badge.progress) / Double(badge.goal), 1)
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(badge.earned ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.secondary.opacity(0.1)))
                if !badge.earned && f > 0 {
                    Circle().trim(from: 0, to: f).stroke(tint.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(1.5)
                }
                Image(systemName: badge.symbol).font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(badge.earned ? AnyShapeStyle(.white) : AnyShapeStyle(Color.secondary.opacity(0.45)))
            }
            .frame(width: 48, height: 48)
            .shadow(color: badge.earned ? tint.opacity(0.35) : .clear, radius: 6, y: 2)
            Text(badge.title).font(.caption.weight(.medium)).multilineTextAlignment(.center)
                .foregroundStyle(badge.earned ? .primary : .secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(caption).font(.caption2).foregroundStyle(.tertiary).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    var caption: String {
        if badge.earned { return date.map { tr("le \(shortDay($0))", "on \(shortDay($0))") } ?? tr("Gagné", "Won") }
        return "\(min(badge.progress, badge.goal))/\(badge.goal)"
    }
}

/// Embers rising for a few seconds, for a month won.
struct EmberRain: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var clock = Start()
    final class Start: ObservableObject { let at = Date() }

    static let length = 5.0

    /// A fixed moment of the rain, for pictures.
    var still: Double? = nil

    var body: some View {
        if let still { rain(still) } else if reduceMotion { EmptyView() } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: Date().timeIntervalSince(clock.at) > Self.length)) { tl in
                rain(tl.date.timeIntervalSince(clock.at))
            }
        }
    }

    private func rain(_ t: Double) -> some View {
        Canvas { ctx, size in
            guard t < Self.length else { return }
            for i in 0..<26 {
                let seed = Double(i) * 12.9898
                let x0 = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude
                let speed = 0.25 + (cos(seed) * 9631.17).truncatingRemainder(dividingBy: 1).magnitude * 0.35
                let delay = Double(i % 9) * 0.18
                let p = (t - delay) * speed
                guard p > 0, p < 1.2 else { continue }
                let x = size.width * x0 + sin(t * 2 + seed) * 6
                let y = size.height * (1.05 - p)
                let r = 1.6 + 1.6 * (1 - p)
                let fade = min(1, (Self.length - t) / 1.2) * max(0, 1 - p)
                let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                ctx.fill(Circle().path(in: rect.insetBy(dx: -r, dy: -r)), with: .color(.orange.opacity(0.18 * fade)))
                ctx.fill(Circle().path(in: rect), with: .color((i % 3 == 0 ? Color.yellow : .orange).opacity(0.9 * fade)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Top of the goal card when last month met the goal.
struct MonthWinBanner: View {
    let win: MonthWin
    var still: Double? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flame.fill").font(.title2).foregroundStyle(.orange.gradient)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Mois réussi !", "Month won!")).font(.headline)
                Text(tr("Objectif tenu en \(Day.date(win.month + "-01").map(monthName) ?? win.month).", "Goal met in \(Day.date(win.month + "-01").map(monthName) ?? win.month)."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.1)))
        .overlay(EmberRain(still: still))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
