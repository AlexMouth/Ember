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
