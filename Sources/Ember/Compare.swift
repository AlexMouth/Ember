import Foundation

/// The same number of days, just before a period.
struct PreviousPeriod: Equatable {
    var first: Date
    var last: Date
    /// When the period includes today, which is not over: its last day before stops at the same time.
    var cutoff: Date?
    var days: Int
    var isToday = false

    var name: String {
        if isToday { return "hier à la même heure" }
        return days == 1 ? "la veille" : "les \(days) jours précédents"
    }

    /// What the base covers, for the tooltip.
    var details: String {
        let style = Date.FormatStyle().day().month(.abbreviated).year()
        let span = days == 1 ? "Comparé au \(first.formatted(style))"
            : "Comparé à la période du \(first.formatted(style)) au \(last.formatted(style))"
        guard let cutoff else { return span + "." }
        return span + ", arrêtée à \(cutoff.formatted(date: .omitted, time: .shortened)) le dernier jour, "
            + "car aujourd'hui n'est pas terminé. L'usage de cette dernière heure est estimé."
    }
}

extension Period {
    /// Nothing comes before everything, nor before days that have not happened.
    func previous(now: Date = Date()) -> PreviousPeriod? {
        let cal = Calendar.current, today = cal.startOfDay(for: now), d = days(now: now)
        guard let first = d.from.flatMap(Day.date) else { return nil }
        let last = min(d.to.flatMap(Day.date) ?? today, today)
        guard first <= last else { return nil }
        // Rounded: a day lasts 23 or 25 hours when the clocks change.
        let n = Int((last.timeIntervalSince(first) / 86400).rounded()) + 1
        guard let f = cal.date(byAdding: .day, value: -n, to: first),
              let l = cal.date(byAdding: .day, value: -n, to: last) else { return nil }
        let running = last == today
        return PreviousPeriod(first: f, last: l, cutoff: running ? cal.date(byAdding: .day, value: -n, to: now) : nil,
                              days: n, isToday: running && n == 1)
    }
}

/// A line under a figure, its shorter form for a narrow tile, and what it is based on.
struct ChangeText: Equatable {
    var long: String, short: String, help: String

    init(_ value: Double, before: Double, _ p: PreviousPeriod) {
        help = p.details
        guard before > 0 else {
            long = value > 0 ? "rien " + p.name : ""
            short = value > 0 ? "rien avant" : ""
            return
        }
        let change = ChangeText.amount(value, before)
        let than = p.isToday ? "à hier à la même heure" : p.days == 1 ? "à la veille" : "aux \(p.days) jours précédents"
        long = change + " par rapport " + than
        short = change + " vs " + (p.isToday ? "hier" : p.days == 1 ? "la veille" : "\(p.days) j avant")
    }

    init(tooShort p: PreviousPeriod, agents: [String]) {
        long = "historique trop court pour comparer"
        short = "historique trop court"
        help = "Usage connu seulement après le \(p.first.formatted(Date.FormatStyle().day().month(.abbreviated).year())) : "
            + agents.joined(separator: ", ") + ". Une comparaison pourrait montrer une fausse hausse."
    }

    /// "+12 %", or "×14" once a percentage stops meaning much.
    static func amount(_ value: Double, _ before: Double) -> String {
        let ratio = value / before
        if ratio >= 10 { return String(format: "×%.0f", ratio) }
        let percent = ((ratio - 1) * 100).rounded()
        return percent == 0 ? "0 %" : String(format: "%@%.0f %%", percent > 0 ? "+" : "−", abs(percent))
    }
}

extension Store {
    /// How the spending and the tokens of a period compare with the period just before, with the same filters.
    func changes(_ period: Period, provider: String? = nil, model: String? = nil, project: String? = nil,
                 now: Date = Date()) -> (cost: ChangeText, tokens: ChangeText)? {
        guard let p = period.previous(now: now) else { return nil }
        let d = period.days(now: now)
        var f = UsageFilter(from: d.from, to: d.to, provider: provider, model: model, project: project)
        let current = filtered(f)
        // Whole days come from the records; a day cut short needs the hours.
        let lastWhole = p.cutoff == nil ? p.last : Calendar.current.date(byAdding: .day, value: -1, to: p.last) ?? p.last
        f.from = Day.string(p.first); f.to = Day.string(lastWhole)
        let whole = filtered(f)
        let part = p.cutoff.map { usage(from: p.last, to: $0, f) } ?? (cost: 0, tokens: 0, providers: [])

        // Usage that starts halfway would make any later period look like a rise.
        let used = Set(current.map(\.provider)).union(whole.map(\.provider)).union(part.providers)
        let start = Day.string(p.first)
        let covered = Set(records.lazy.filter { $0.day <= start }.map(\.provider))
        let missing = used.subtracting(covered)
        guard missing.isEmpty else {
            let text = ChangeText(tooShort: p, agents: missing.map { providerName($0) }.sorted())
            return (text, text)
        }
        return (ChangeText(totalCost(current), before: totalCost(whole) + part.cost, p),
                ChangeText(Double(totalTokens(current)), before: Double(totalTokens(whole)) + part.tokens, p))
    }

    /// Usage between two times. An hour only partly inside counts for that part.
    private func usage(from: Date, to: Date, _ f: UsageFilter) -> (cost: Double, tokens: Double, providers: Set<String>) {
        let a = from.timeIntervalSince1970, b = to.timeIntervalSince1970
        var out: (cost: Double, tokens: Double, providers: Set<String>) = (0, 0, [])
        for h in hours where (f.provider == nil || h.provider == f.provider) && (f.model == nil || h.model == f.model)
            && (f.project == nil || h.projectKey == f.project) {
            let start = Double(h.hour) * 3600
            let share = (min(b, start + 3600) - max(a, start)) / 3600
            guard share > 0 else { continue }
            out.cost += h.cost * share
            out.tokens += Double(h.tokens) * share
            out.providers.insert(h.provider)
        }
        return out
    }
}
