import Foundation

/// The last full week, from Monday to Sunday, whatever the first day of the week on this Mac.
enum WeekReport {
    /// Monday at this hour, so that nothing arrives during the night.
    static let hour = 8

    /// The week to sum up, or nil early on Monday: its report is not due, and the one before is too old.
    static func week(now: Date) -> Period? {
        let cal = Calendar.current, today = cal.startOfDay(for: now)
        let sinceMonday = (cal.component(.weekday, from: today) + 5) % 7  // Sunday is 1
        if sinceMonday == 0, cal.component(.hour, from: now) < hour { return nil }
        guard let from = cal.date(byAdding: .day, value: -sinceMonday - 7, to: today),
              let to = cal.date(byAdding: .day, value: 6, to: from) else { return nil }
        return Period(range: .custom, from: from, to: to)
    }
}

extension Store {
    /// What the weekly notification says. Nothing to say about a week without spending.
    func weekNotice(now: Date = Date()) -> (notice: Notice, monday: String)? {
        guard let week = WeekReport.week(now: now) else { return nil }
        let monday = Day.string(week.from)
        let used = filtered(week.filter())
        let total = totalCost(used)
        guard total > 0 else { return nil }

        let style = Date.FormatStyle(locale: Lang.locale).day(.twoDigits).month(.twoDigits)
        let from = week.from.formatted(style), to = week.to.formatted(style)
        var line = tr("Du \(from) au \(to) : \(money(total))", "\(from) to \(to): \(money(total))")
        if let change = changes(week, now: now)?.cost.long, !change.isEmpty { line += ", " + change }
        var body = line + "."
        let projects = breakdown(used, by: \.projectKey, name: \.project)
        if let top = projects.first(where: { !$0.key.isEmpty && !$0.name.isEmpty && $0.cost > 0 }) {
            body += tr("\nProjet principal : \(top.name), \(money(top.cost)) (\(shareText(top.cost / total))).", "\nTop project: \(top.name), \(money(top.cost)) (\(shareText(top.cost / total))).")
        }
        return (Notice(title: tr("Ember — bilan de la semaine", "Ember — weekly summary"), body: body, id: "week " + monday), monday)
    }

    /// Told once a week, after a reading: the Mac may have been off on Monday.
    func checkWeek(now: Date = Date()) {
        guard weekReport, let due = weekNotice(now: now), weekReportSent != due.monday else { return }
        alert(due.notice) { self.weekReportSent = due.monday }
    }
}
