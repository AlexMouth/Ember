import Foundation

/// A day that costs far more than usual: often an AI stuck in a loop, or a task bigger than intended.
enum UnusualDay {
    /// Today must cost at least this many usual days.
    static let factor = 3.0
    /// Below this many days with spend, there is no "usual" day yet.
    static let minDays = 7
    /// In dollars (API equivalent): below it, even a large ratio is not worth a notification.
    static let minimum = 10.0

    /// The median cost of the days with spend before `today` ("yyyy-MM-dd"). The median ignores a few
    /// exceptional days, and days without any use do not pull it down.
    static func usual(daily: [String: Double], today: String) -> Double? {
        let days = daily.filter { $0.key < today && $0.value >= 0.01 }.values.sorted()
        guard days.count >= minDays else { return nil }
        let mid = days.count / 2
        return days.count % 2 == 1 ? days[mid] : (days[mid - 1] + days[mid]) / 2
    }

    static func isUnusual(today: Double, usual: Double) -> Bool {
        today >= minimum && today >= factor * usual
    }
}

extension Store {
    /// The cost of a usual day, or nil without enough history.
    func usualDay(now: Date = Date()) -> Double? {
        UnusualDay.usual(daily: Forecast.daily(records, cost: cost, now: now), today: Day.string(now))
    }

    /// "2.1× usual", for today next to a usual day; nil when there is nothing to compare.
    static func timesUsual(_ today: Double, usual: Double?) -> String? {
        guard let usual, usual > 0, today >= 0.01 else { return nil }
        let r = today / usual
        let n = r.formatted(.number.precision(.fractionLength(r < 10 ? 1 : 0)).locale(Lang.locale))
        return tr("\(n)× d'habitude", "\(n)× usual")
    }

    /// What the notification says, or nil when today is an ordinary day.
    func unusualNotice(now: Date = Date()) -> (notice: Notice, day: String)? {
        let day = Day.string(now)
        let daily = Forecast.daily(records, cost: cost, now: now)
        let spent = daily[day] ?? 0
        guard let usual = UnusualDay.usual(daily: daily, today: day), UnusualDay.isUnusual(today: spent, usual: usual)
        else { return nil }
        let times = Int((spent / usual).rounded(.down))
        var body = tr("Aujourd'hui : \(money(spent)), soit \(times) fois une journée habituelle (\(money(usual))).",
                      "Today: \(money(spent)), \(times) times a usual day (\(money(usual))).")
        let used = records.filter { $0.day == day }
        if let top = breakdown(used, by: \.projectKey, name: \.project).first(where: { !$0.key.isEmpty && !$0.name.isEmpty && $0.cost > 0 }) {
            body += tr("\nProjet principal : \(top.name), \(money(top.cost)).", "\nTop project: \(top.name), \(money(top.cost)).")
        }
        body += tr("\nUne IA tourne peut-être en boucle.", "\nAn AI may be stuck in a loop.")
        return (Notice(title: tr("Ember — journée inhabituelle", "Ember — unusual day"), body: body, id: "unusual " + day), day)
    }

    /// Told at most once a day, after a reading.
    func checkUnusual(now: Date = Date()) {
        guard unusualAlert, let due = unusualNotice(now: now), unusualSent != due.day else { return }
        alert(due.notice) { self.unusualSent = due.day }
    }
}
