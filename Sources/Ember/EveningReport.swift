import SwiftUI

/// Days without any AI spend: the current streak and how the month splits between quiet and active days.
struct QuietDays: Equatable {
    enum State: Equatable { case quiet, active, future, unknown }
    struct Dot: Equatable { var day: String; var state: State }

    /// Quiet days in a row, ending today (today counts when nothing was spent yet).
    var streak: Int
    /// Longest run of quiet days this month, today included.
    var longest: Int
    var activeDays: Int
    /// Days of the month so far, today included, that the history covers.
    var knownDays: Int
    var monthSpent: Double
    /// Most recent quiet day before today, if any.
    var lastQuiet: String?
    var dots: [Dot]

    var perActiveDay: Double { activeDays > 0 ? monthSpent / Double(activeDays) : 0 }

    /// Under this, a day counts as without AI.
    static let threshold = 0.01
    /// The card waits for this many days of history.
    static let minHistory = 7

    /// `daily` is cost per "yyyy-MM-dd" day; `firstDay` the oldest day in the history.
    nonisolated static func make(daily: [String: Double], firstDay: String?, now: Date = Date(),
                                 calendar cal: Calendar = .current) -> QuietDays? {
        guard let firstDay else { return nil }
        let fmt = Forecast.formatter(cal)
        let today = cal.startOfDay(for: now)
        func quiet(_ key: String) -> Bool { (daily[key] ?? 0) < threshold }

        var streak = 0
        var lastQuiet: String?
        // Streak: walk back from today while days are quiet.
        var d = today
        while true {
            let key = fmt.string(from: d)
            guard key >= firstDay, quiet(key), let prev = cal.date(byAdding: .day, value: -1, to: d) else { break }
            streak += 1
            d = prev
        }
        // Last quiet day before today, within the history (at most a year back).
        d = cal.date(byAdding: .day, value: -1, to: today) ?? today
        for _ in 0..<366 {
            let key = fmt.string(from: d)
            guard key >= firstDay else { break }
            if quiet(key) { lastQuiet = key; break }
            guard let prev = cal.date(byAdding: .day, value: -1, to: d) else { break }
            d = prev
        }

        guard let month = cal.dateInterval(of: .month, for: now),
              let count = cal.range(of: .day, in: .month, for: now)?.count else { return nil }
        var dots: [Dot] = []
        var active = 0, known = 0, run = 0, longest = 0
        var spent = 0.0
        for i in 0..<count {
            guard let day = cal.date(byAdding: .day, value: i, to: month.start) else { continue }
            let key = fmt.string(from: day)
            let state: State
            if day > today { state = .future }
            else if key < firstDay { state = .unknown }
            else if quiet(key) { state = .quiet }
            else { state = .active }
            dots.append(Dot(day: key, state: state))
            switch state {
            case .quiet: known += 1; run += 1; longest = max(longest, run)
            case .active: known += 1; active += 1; run = 0; spent += daily[key] ?? 0
            default: run = 0
            }
        }
        return QuietDays(streak: streak, longest: longest, activeDays: active, knownDays: known,
                         monthSpent: spent, lastQuiet: lastQuiet, dots: dots)
    }
}

extension Store {
    /// Cost per day over the whole history, and its first day.
    func dailyHistory() -> (daily: [String: Double], first: String?) {
        var daily: [String: Double] = [:]
        var first: String?
        for r in records {
            if first.map({ r.day < $0 }) ?? true { first = r.day }
            daily[r.day, default: 0] += cost(r)
        }
        return (daily, first)
    }

    /// nil until the history covers `QuietDays.minHistory` days.
    var quietDays: QuietDays? {
        let h = dailyHistory()
        guard let first = h.first, let start = Day.date(first),
              let days = Calendar.current.dateComponents([.day], from: start, to: Date()).day,
              days >= QuietDays.minHistory - 1 else { return nil }
        return QuietDays.make(daily: h.daily, firstDay: first)
    }

    /// The evening summary of today, or nil before the chosen hour.
    func eveningNotice(now: Date = Date(), calendar cal: Calendar = .current) -> Notice? {
        guard cal.component(.hour, from: now) >= eveningHour else { return nil }
        let day = Day.string(now)
        let h = dailyHistory()
        let spent = h.daily[day] ?? 0
        let title = tr("Ember — bilan du jour", "Ember — today's summary")
        let id = "evening " + day
        if spent < QuietDays.threshold {
            var body = tr("Journée sans IA.", "A day without AI.")
            if let q = QuietDays.make(daily: h.daily, firstDay: h.first, now: now, calendar: cal), q.streak > 1 {
                body += tr(" \(q.streak) jours d'affilée.", " \(q.streak) days in a row.")
            }
            return Notice(title: title, body: body, id: id)
        }
        let messages = records.filter { $0.day == day }.reduce(0) { $0 + $1.messages }
        var line = tr("Aujourd'hui : \(money(spent))", "Today: \(money(spent))")
        if messages > 0 { line += tr(", \(messages) messages", ", \(messages) messages") }
        let usual = UnusualDay.usual(daily: Forecast.daily(records, cost: cost, now: now), today: day)
        if let times = Store.timesUsual(spent, usual: usual) { line += " (\(times))" }
        var body = line + "."
        let month = String(day.prefix(7))
        let monthSpent = h.daily.filter { $0.key.hasPrefix(month) }.values.reduce(0, +)
        body += tr("\nCe mois-ci : \(money(monthSpent)).", "\nThis month: \(money(monthSpent)).")
        return Notice(title: title, body: body, id: id)
    }

    /// Once a day, from the chosen hour on.
    func checkEvening(now: Date = Date()) {
        let day = Day.string(now)
        guard eveningReport, eveningSent != day, let notice = eveningNotice(now: now) else { return }
        alert(notice) { self.eveningSent = day }
    }
}

/// Overview: the streak of quiet days, the month day by day and the badges.
struct QuietDaysCard: View {
    let quiet: QuietDays
    let rewards: Store.RewardsState?

    var body: some View {
        Section_(title: tr("Jours sans IA et badges", "Days without AI and badges"), trailing: tr("\(quiet.activeDays) jours actifs sur \(quiet.knownDays)", "\(quiet.activeDays) active days of \(quiet.knownDays)")) {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 24) {
                    ChartStat(label: tr("Sans IA d'affilée", "Quiet in a row"), value: days(quiet.streak), big: true)
                    ChartStat(label: tr("Plus longue pause ce mois", "Longest break this month"), value: days(quiet.longest))
                    ChartStat(label: tr("Par jour actif", "Per active day"), value: money(quiet.perActiveDay))
                    if let last = quiet.lastQuiet, quiet.streak == 0 {
                        ChartStat(label: tr("Dernier jour sans IA", "Last day without AI"), value: shortDate(last))
                    }
                    Spacer()
                }
                HStack(spacing: 4) {
                    ForEach(quiet.dots, id: \.day) { dot in
                        Circle().fill(color(dot.state)).frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(Color.secondary.opacity(dot.state == .future ? 0.4 : 0), lineWidth: 1))
                            .help(shortDate(dot.day) + " — " + label(dot.state))
                    }
                }
                .accessibilityHidden(true)
                HStack(spacing: 14) {
                    legend(.active); legend(.quiet)
                }
                .font(.caption).foregroundStyle(.secondary)
                if let rewards {
                    Divider()
                    BadgeRows(state: rewards)
                }
            })
        }
        .accessibilityElement(children: .combine)
    }

    func days(_ n: Int) -> String { n <= 1 ? tr("\(n) jour", "\(n) day") : tr("\(n) jours", "\(n) days") }

    func color(_ s: QuietDays.State) -> Color {
        switch s {
        case .active: return EmberTokens.Colors.warning
        case .quiet: return EmberTokens.Colors.success
        case .future: return .clear
        case .unknown: return Color.secondary.opacity(0.15)
        }
    }

    func label(_ s: QuietDays.State) -> String {
        switch s {
        case .active: return tr("avec IA", "with AI")
        case .quiet: return tr("sans IA", "without AI")
        case .future: return tr("à venir", "to come")
        case .unknown: return tr("avant l'historique", "before the history")
        }
    }

    func legend(_ s: QuietDays.State) -> some View {
        HStack(spacing: 4) { Circle().fill(color(s)).frame(width: 7, height: 7); Text(label(s)) }
    }

    func shortDate(_ day: String) -> String {
        guard let d = Day.date(day) else { return day }
        return d.formatted(.dateTime.day().month(.abbreviated).locale(Lang.locale))
    }
}

/// Settings: the evening notification.
struct EveningReportGroup: View {
    @EnvironmentObject var store: Store

    var body: some View {
        SettingsGroup(tr("Bilan du soir", "Evening summary"), footer: tr("Une notification par jour : la dépense du jour comparée à une journée habituelle et le total du mois, ou le nombre de jours sans IA d'affilée.", "One notification a day: today's spend next to a usual day and the month's total, or the number of days without AI in a row.")) {
            SettingsRow(symbol: "moon.stars", title: tr("Envoyer un bilan chaque soir", "Send a summary every evening")) {
                Toggle(tr("Envoyer un bilan chaque soir", "Send a summary every evening"), isOn: store.$eveningReport).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "clock", title: tr("À partir de", "From")) {
                Picker(tr("À partir de", "From"), selection: store.$eveningHour) {
                    ForEach(17...23, id: \.self) { h in
                        Text(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())?
                            .formatted(.dateTime.hour().minute().locale(Lang.locale)) ?? "\(h):00").tag(h)
                    }
                }
                .labelsHidden().fixedSize()
            }
            .disabled(!store.eveningReport)
        }
    }
}
