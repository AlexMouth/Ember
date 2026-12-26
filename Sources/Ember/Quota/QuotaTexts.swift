import Foundation

func aheadText(_ i: QuotaInfo) -> String {
    i.ahead >= 0 ? decimal(i.ahead, signed: true) + tr(" pts d'avance", " pts ahead") : decimal(-i.ahead) + tr(" pts de retard", " pts behind")
}

/// "relevé du 28/11 à 8 h 04"
func readingText(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.day, .month, .hour, .minute], from: d)
    return Lang.french ? String(format: "relevé du %d/%02d à %d h %02d", c.day ?? 0, c.month ?? 0, c.hour ?? 0, c.minute ?? 0)
        : String(format: "read on %d/%d at %d:%02d", c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
}

/// Clock time of a moment in the window: the hour for a session, the day and hour for a week.
func quotaTime(_ d: Date, week: Bool) -> String {
    d.formatted(week ? Date.FormatStyle(locale: Lang.locale).weekday(.abbreviated).hour().minute()
                     : Date.FormatStyle(locale: Lang.locale).hour().minute())
}

/// "40 min", "3 h 10 min" or "2 j" for long spans.
func spanText(_ t: TimeInterval) -> String {
    t >= 48 * 3600 ? tr("\(Int(t / 86400)) j", "\(Int(t / 86400)) d") : durationText(t)
}

extension QuotaInfo {
    var isWeek: Bool { q.windowMinutes >= 1440 }

    /// "Vide vers 01:20, 40 min avant le reset", when the quota runs out before the reset.
    var emptyAlert: String? {
        guard let out = runsOutAt, out < end else { return nil }
        let t = quotaTime(out, week: isWeek), gap = spanText(end.timeIntervalSince(out))
        return tr("Vide vers \(t), \(gap) avant le reset", "Empty around \(t), \(gap) before the reset")
    }

    /// What to do: the pace that lasts until the reset, or what is left at the reset.
    var advice: String? {
        guard let p = projected else { return nil }
        if p >= 0 { return String(format: tr("Au rythme actuel : ≈ %.0f %% restants au reset", "At the current pace: ≈ %.0f%% left at the reset"), p) }
        let units = end.timeIntervalSince(now) / (isWeek ? 86400 : 3600)
        guard units > 0 else { return nil }
        let rate = decimal(remaining / units) + Lang.percent
        return isWeek ? tr("Ralentis à ≈ \(rate) par jour pour tenir jusqu'au reset", "Slow down to ≈ \(rate) a day to last until the reset")
                      : tr("Ralentis à ≈ \(rate) par heure pour tenir jusqu'au reset", "Slow down to ≈ \(rate) an hour to last until the reset")
    }

    /// Round hours (or midnights for a week) to label, the reset excluded: it gets its own label.
    var ticks: [Date] {
        let cal = Calendar.current
        let step: Calendar.Component = isWeek ? .day : .hour
        let span = end.timeIntervalSince(start)
        let every = isWeek ? max(1, Int((span / 86400 / 4).rounded(.up))) : max(1, Int((span / 3600 / 5).rounded(.up)))
        guard var t = cal.dateInterval(of: step, for: start)?.end else { return [] }
        var out: [Date] = []
        while t < end.addingTimeInterval(-span * 0.2) {  // room for the "reset" label
            out.append(t)
            t = cal.date(byAdding: step, value: every, to: t) ?? end
        }
        return out
    }
}
