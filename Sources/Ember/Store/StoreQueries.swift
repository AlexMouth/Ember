import Foundation
import SwiftUI
import UserNotifications

/// What the views ask: periods, costs, prices, forecasts.
extension Store {
    // MARK: queries

    /// Re-reads the price files and recomputes every cost.
    func reloadPrices() {
        Pricing.shared.reload()
        pricesChanged()
    }

    func pricesChanged() {
        costCache.removeAll()
        objectWillChange.send()
        rescan = refreshing  // hourly buckets and sessions carry costs computed at scan time
        stale = true
        refresh()
    }

    /// Asks models.dev for new prices, at most once a day (one hour after a failure) unless `force` is set.
    func refreshPrices(force: Bool = false) {
        guard started, !pricesUpdating, !SnapshotMode.on else { return }
        let checked = Pricing.shared.checked
        if !force {
            guard autoPrices, abs((checked.date ?? .distantPast).timeIntervalSinceNow) > 86_400,
                  Date().timeIntervalSince(pricesTried) > 3600 else { return }
        }
        pricesUpdating = true; pricesTried = Date()
        Task.detached(priority: .utility) {
            let answer = await PriceDownload.fetch(etag: checked.etag)
            let changed = Pricing.shared.apply(answer)
            // The long-request and rerouting rules come from the repository, signed. A failure keeps those in use.
            let rules = await RulesDownload.fetch().map { RulesDownload.apply($0.data, signature: $0.signature) } ?? false
            await MainActor.run {
                self.pricesUpdating = false
                if case .failed(let why) = answer { self.pricesProblem = why } else { self.pricesProblem = nil }
                if rules { self.reloadPrices() } else if changed { self.pricesChanged() }
            }
        }
    }

    func cost(_ r: UsageRecord) -> Double {
        if let c = costCache[r.id] { return c }
        let c = Pricing.shared.cost(r)
        costCache[r.id] = c
        return c
    }

    func filtered(_ range: Range, provider: String? = nil) -> [UsageRecord] {
        filtered(Period(range: range).filter(provider: provider))
    }

    func filtered(_ f: UsageFilter) -> [UsageRecord] {
        if let hit = byFilter[f] { return hit }
        let v = records.filter(f.contains)
        byFilter[f] = v
        return v
    }

    /// Name shown for a project, even when no visible record mentions it any more.
    func projectName(_ key: String) -> String {
        let name = (records.first { $0.projectKey == key } ?? all.records.first { $0.projectKey == key })?.project
            ?? ProjectNames([key]).label(key)
        return name.isEmpty ? "—" : name
    }

    func totalCost(_ rs: [UsageRecord]) -> Double { rs.reduce(0) { $0 + cost($1) } }
    func totalTokens(_ rs: [UsageRecord]) -> Int { rs.reduce(0) { $0 + $1.totalTokens } }

    var monthRecords: [UsageRecord] {
        let prefix = String(Day.string(Date()).prefix(7))
        return memo("m|\(prefix)") { records.filter { $0.day.hasPrefix(prefix) } }
    }
    var monthCost: Double { totalCost(monthRecords) }
    var todayCost: Double {
        let today = Day.string(Date())
        return totalCost(memo("d|\(today)") { records.filter { $0.day == today } })
    }

    func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>,
                   name: KeyPath<UsageRecord, String>? = nil) -> [Breakdown] {
        Store.breakdown(rs, by: key, name: name, cost: cost)
    }

    /// Groups records by a field and totals each group once, sorted by cost, then tokens, then name.
    /// Groups with neither tokens nor cost are left out, unless there is nothing else to show (Kiro).
    nonisolated static func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>,
                                      name: KeyPath<UsageRecord, String>? = nil, cost: (UsageRecord) -> Double) -> [Breakdown] {
        var acc: [String: Breakdown] = [:]
        for r in rs {
            let k = r[keyPath: key]
            var b = acc[k] ?? Breakdown(key: k, name: r[keyPath: name ?? key])
            b.cost += cost(r)
            b.tokens += r.totalTokens
            acc[k] = b
        }
        let used = acc.values.filter { $0.cost > 0 || $0.tokens > 0 }
        return (used.isEmpty ? Array(acc.values) : used).sorted {
            ($0.cost, $0.tokens, $1.name, $1.key) > ($1.cost, $1.tokens, $0.name, $0.key)
        }
    }

    func dropCaches() {
        filterCache.removeAll(); byFilter.removeAll(); costCache.removeAll(); forecastCache = nil; usualCache = nil
    }

    /// Keys embed the cutoff day, so a cached entry can never outlive midnight.
    func memo(_ key: String, _ make: () -> [UsageRecord]) -> [UsageRecord] {
        if let hit = filterCache[key] { return hit }
        let v = make()
        filterCache[key] = v
        return v
    }

    var monthProjection: Double { monthForecast.value }

    /// Kept for an hour at most: the part of today still to come changes slowly.
    var monthForecast: MonthForecast {
        let now = Date()
        let key = Day.string(now) + "|\(Int(now.timeIntervalSince1970 / 3600))"
        if let hit = forecastCache, hit.key == key { return hit.value }
        let v = Forecast.month(spent: monthCost, daily: Forecast.daily(records, cost: cost, now: now), now: now)
        forecastCache = (key, v)
        return v
    }

    /// Linear projection of a month's spend from the time really elapsed, today's hours included.
    /// The first day counts as a full one: a few hours are too short to extrapolate a whole month from.
    nonisolated static func projection(_ spent: Double, now: Date = Date(), calendar cal: Calendar = .current) -> Double {
        guard let month = cal.dateInterval(of: .month, for: now) else { return spent }
        return spent * month.duration / max(now.timeIntervalSince(month.start), 86400)
    }

    /// Spend over the trailing N hours, from hourly buckets (works offline, no account needed).
    func rolling(hours n: Int, provider: String? = nil) -> (tokens: Int, cost: Double) {
        let now = Int(Date().timeIntervalSince1970 / 3600)
        let hs = hours.filter { $0.hour > now - n && (provider == nil || $0.provider == provider) }
        return (hs.reduce(0) { $0 + $1.tokens }, hs.reduce(0) { $0 + $1.cost })
    }

    /// $/hour over the last 3 active-hour window.
    var burnRate: Double { rolling(hours: 3).cost / 3 }

    func providerName(_ id: String) -> String { (providers + all.providers).first { $0.id == id }?.name ?? id }
}
