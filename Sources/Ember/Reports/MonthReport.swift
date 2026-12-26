import Foundation

/// The last full month, told on the 1st.
enum MonthReport {
    /// The 1st at this hour, so that nothing arrives during the night.
    static let hour = 8

    /// First and last day of the month to sum up, or nil early on the 1st.
    static func month(now: Date, calendar cal: Calendar = .current) -> (from: Date, to: Date)? {
        let today = cal.startOfDay(for: now)
        if cal.component(.day, from: today) == 1, cal.component(.hour, from: now) < hour { return nil }
        guard let thisMonth = cal.dateInterval(of: .month, for: today)?.start,
              let from = cal.date(byAdding: .month, value: -1, to: thisMonth),
              let to = cal.date(byAdding: .day, value: -1, to: thisMonth) else { return nil }
        return (from, to)
    }

    /// The change against the month before, or nil without a month before to compare with.
    static func change(_ now: Double, before: Double) -> String? {
        guard before > 0 else { return nil }
        let p = (now / before - 1) * 100
        return p.rounded() == 0 ? "=" : String(format: "%@%.0f", p > 0 ? "+" : "−", abs(p)) + Lang.percent
    }
}

extension Store {
    /// What the monthly notification says. Nothing to say about a month without spending.
    func monthNotice(now: Date = Date()) -> (notice: Notice, month: String)? {
        guard let m = MonthReport.month(now: now) else { return nil }
        let key = String(Day.string(m.from).prefix(7))
        let used = records.filter { $0.day.hasPrefix(key) }
        let total = totalCost(used)
        guard total > 0 else { return nil }

        let name = m.from.formatted(Date.FormatStyle(locale: Lang.locale).month(.wide))
        var body = tr("\(name.capitalized) : \(money(total))", "\(name.capitalized): \(money(total))")
        if let before = Calendar.current.date(byAdding: .month, value: -1, to: m.from) {
            let prevKey = String(Day.string(before).prefix(7))
            let prevName = before.formatted(Date.FormatStyle(locale: Lang.locale).month(.wide))
            // A month half covered would look like a rise: compare only when its first day is known.
            let covered = records.contains { $0.day <= Day.string(before) }
            if covered, let change = MonthReport.change(total, before: totalCost(records.filter { $0.day.hasPrefix(prevKey) })) {
                body += tr(", \(change) par rapport à \(prevName)", ", \(change) compared with \(prevName)")
            }
        }
        body += "."
        if let ai = breakdown(used, by: \.provider).first(where: { $0.cost > 0 }) {
            body += tr("\nIA principale : \(providerName(ai.key)), \(money(ai.cost)) (\(shareText(ai.cost / total))).",
                       "\nTop AI: \(providerName(ai.key)), \(money(ai.cost)) (\(shareText(ai.cost / total))).")
        }
        if let top = breakdown(used, by: \.projectKey, name: \.project).first(where: { !$0.key.isEmpty && !$0.name.isEmpty && $0.cost > 0 }) {
            body += tr("\nProjet principal : \(top.name), \(money(top.cost)).", "\nTop project: \(top.name), \(money(top.cost)).")
        }
        if let day = breakdown(used, by: \.day).first(where: { $0.cost > 0 }), let date = Day.date(day.key) {
            let d = date.formatted(Date.FormatStyle(locale: Lang.locale).day(.twoDigits).month(.twoDigits))
            body += tr("\nJour le plus chargé : \(d), \(money(day.cost)).", "\nBusiest day: \(d), \(money(day.cost)).")
        }
        return (Notice(title: tr("Ember — bilan du mois", "Ember — monthly summary"), body: body, id: "month " + key), key)
    }

    /// Told once a month, after a reading: the Mac may have been off on the 1st.
    func checkMonth(now: Date = Date()) {
        guard monthReport, let due = monthNotice(now: now), monthReportSent != due.month else { return }
        alert(due.notice) { self.monthReportSent = due.month }
    }
}
