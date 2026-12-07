import Foundation

/// A small file other apps can read (Ultimate Dashboard): today's spend, the month, the last 7 days,
/// the quotas and the live conversations. Written in ~/Library/Application Support/Ember/summary.json
/// after each refresh, only when something changed. Ember never reads it.
struct EmberSummary: Codable, Equatable {
    struct DaySpend: Codable, Equatable { var day: String; var cost: Double }
    struct AgentSpend: Codable, Equatable { var id: String; var name: String; var today: Double; var week: Double }
    struct Quota: Codable, Equatable {
        var provider: String; var label: String; var usedPercent: Double; var resetsAt: Date?; var live: Bool
    }

    /// Raised only when a field changes meaning or disappears; new fields keep the same version.
    var version = 1
    var updatedAt = Date()
    var todayCost: Double
    var monthCost: Double
    var monthProjection: Double
    var monthlyBudget: Double?
    var usualDay: Double?
    var todayTokens: Int
    var week: [DaySpend]
    var agents: [AgentSpend]
    var quotas: [Quota]
    var liveSessions: Int

    static var url: URL { URL(fileURLWithPath: Paths.support).appendingPathComponent("summary.json") }

    /// Same content, whatever the time it was written.
    func sameAs(_ other: EmberSummary) -> Bool {
        var a = self, b = other
        a.updatedAt = .distantPast; b.updatedAt = .distantPast
        return a == b
    }
}

extension Store {
    func makeSummary(now: Date = Date()) -> EmberSummary {
        let cal = Calendar.current
        let today = Day.string(now)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: now).map(Day.string) }
        var byDay: [String: Double] = [:]
        var agents: [String: EmberSummary.AgentSpend] = [:]
        let first = days.first ?? today
        for r in records where r.day >= first {
            let c = cost(r)
            byDay[r.day, default: 0] += c
            var a = agents[r.provider] ?? .init(id: r.provider, name: providerName(r.provider), today: 0, week: 0)
            a.week += c
            if r.day == today { a.today += c }
            agents[r.provider] = a
        }
        let round = { (v: Double) in (v * 100).rounded() / 100 }
        return EmberSummary(
            todayCost: round(todayCost), monthCost: round(monthCost),
            monthProjection: round(Forecast.month(spent: monthCost, daily: Forecast.daily(records, cost: cost, now: now), now: now).value),
            monthlyBudget: monthlyBudget > 0 ? monthlyBudget : nil,
            usualDay: usualDay(now: now).map(round),
            todayTokens: totalTokens(records.filter { $0.day == today }),
            week: days.map { .init(day: $0, cost: round(byDay[$0] ?? 0)) },
            agents: agents.values.map { var a = $0; a.today = round(a.today); a.week = round(a.week); return a }
                .sorted { $0.week > $1.week },
            quotas: quotas.map { q in
                let info = info(q)
                return .init(provider: q.provider, label: q.label, usedPercent: q.usedPercent,
                             resetsAt: q.resetsAt, live: q.source == "live" && !info.isStale)
            },
            liveSessions: liveSessions.count)
    }
}

/// Writes the summary off the main thread, skipping a write when nothing changed.
@MainActor
enum SummaryWriter {
    private static var last: EmberSummary?
    private static let queue = DispatchQueue(label: "ember.summary", qos: .utility)

    static func write(_ summary: EmberSummary) {
        if let last, last.sameAs(summary) { return }
        last = summary
        queue.async {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            guard let data = try? enc.encode(summary) else { return }
            try? data.write(to: EmberSummary.url, options: .atomic)  // atomic: a reader never sees half a file
        }
    }
}
