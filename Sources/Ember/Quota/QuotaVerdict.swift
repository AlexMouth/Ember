import Foundation

/// What a quota means for the next days, in one sentence: the first thing the small window and the pages say.
struct QuotaVerdict: Equatable {
    enum Mood: Equatable {
        /// Lasts until the reset.
        case calm
        /// Runs out before the reset at the current pace.
        case fast
        /// Nothing left.
        case empty
        /// The level is a guess, or the last reading is old.
        case guess
    }

    var mood: Mood
    var title: String
    var detail: String

    var badge: String {
        switch mood {
        case .calm: tr("Tout va bien", "All good")
        case .fast: tr("Trop vite", "Too fast")
        case .empty: tr("Épuisé", "Used up")
        case .guess: tr("Estimation", "Estimate")
        }
    }

    /// `name` as said in a sentence ("Claude"). `now` only serves to say "today".
    static func make(_ i: QuotaInfo, name: String) -> QuotaVerdict {
        let reset = i.q.resetsAt.map { resetSentence($0, now: i.now) } ?? ""
        if i.isStale, let read = i.readAt {
            return QuotaVerdict(mood: .guess, title: unreadable(name), detail: readingText(read).capitalizedFirst)
        }
        if i.isExhausted {
            return QuotaVerdict(mood: .empty, title: tr("Ton quota \(name) est épuisé", "Your \(name) quota is used up"), detail: reset)
        }
        if let out = i.runsOutAt, out < i.end {
            let t = roughTime(out, week: i.isWeek, now: i.now), gap = spanHours(i.end.timeIntervalSince(out))
            return QuotaVerdict(mood: .fast, title: tr("\(owner(i, name)) s'arrête \(t)", "\(owner(i, name)) runs out \(t)"),
                                detail: tr("\(gap) avant le reset", "\(gap) before the reset"))
        }
        return QuotaVerdict(mood: .calm, title: tr("Tu peux continuer, tout tient jusqu'au reset", "Keep going, everything lasts until the reset"),
                            detail: reset.isEmpty ? name : name + ", " + reset.lowercasedFirst)
    }

    static func unreadable(_ name: String) -> String {
        tr("Ember n'arrive plus à lire ton quota \(name)", "Ember can't read your \(name) quota any more")
    }

    /// The level against the even pace, then the reset: "Il te reste 40 %, contre 52 % attendus à ce stade."
    static func sentence(_ i: QuotaInfo) -> String {
        var out = tr("Il te reste \(pct(i.remaining)), contre \(pct(i.expectedRemaining)) attendus à ce stade.",
                     "You have \(pct(i.remaining)) left, against \(pct(i.expectedRemaining)) expected by now.")
        if let r = i.q.resetsAt { out += " " + resetSentence(r, now: i.now) + "." }
        return out
    }

    /// "Ta semaine Claude", "Ta session Claude" or "Ton quota Claude" for any other length.
    private static func owner(_ i: QuotaInfo, _ name: String) -> String {
        let model = i.q.scope.map { " " + $0 } ?? ""
        switch i.q.windowMinutes {
        case 7 * 1440: return tr("Ta semaine \(name)\(model)", "Your \(name)\(model) week")
        case 5 * 60: return tr("Ta session \(name)", "Your \(name) session")
        default: return tr("Ton quota \(name)", "Your \(name) quota")
        }
    }

    /// "mercredi vers 23 h" for a week, "vers 17:40" for a session.
    static func roughTime(_ d: Date, week: Bool, now: Date, calendar cal: Calendar = .current) -> String {
        guard week else { return tr("vers\u{00A0}", "around\u{00A0}") + quotaTime(d, week: false) }
        let hour = cal.dateInterval(of: .hour, for: d.addingTimeInterval(1800))?.start ?? d
        let at = tr("vers\u{00A0}", "around\u{00A0}") + hourName(cal.component(.hour, from: hour))
        if cal.isDate(hour, inSameDayAs: now) { return tr("aujourd'hui ", "today ") + at }
        let day = Date.FormatStyle(locale: Lang.locale)
        // Beyond a week the name of the day would point to the wrong one.
        let name = hour.timeIntervalSince(now) < 6 * 86_400 ? tr("", "on ") + hour.formatted(day.weekday(.wide))
            : tr("le ", "on ") + hour.formatted(day.day().month(.wide))
        return name + " " + at
    }

    /// "Reset vendredi à 09:00", or only the time when it is today.
    static func resetSentence(_ d: Date, now: Date, calendar cal: Calendar = .current) -> String {
        let f = Date.FormatStyle(locale: Lang.locale), time = d.formatted(f.hour().minute())
        if cal.isDate(d, inSameDayAs: now) { return tr("Reset à \(time)", "Resets at \(time)") }
        let day = d.timeIntervalSince(now) < 6 * 86_400 ? d.formatted(f.weekday(.wide)) : d.formatted(f.day().month(.wide))
        return tr("Reset \(day) à \(time)", "Resets \(day) at \(time)")
    }

    /// Hours up to three days, then days: "34 h", "5 j".
    static func spanHours(_ t: TimeInterval) -> String {
        t < 3600 ? durationText(t) : t < 72 * 3600 ? "\(Int((t / 3600).rounded())) h" : spanText(t)
    }
}

extension QuotaInfo {
    /// The quota to talk about first: the one that runs out the soonest, else the one with the least left.
    static func mostUrgent(_ infos: [QuotaInfo]) -> QuotaInfo? {
        infos.filter { $0.runsOutAt != nil && !$0.isExhausted }.min { $0.runsOutAt! < $1.runsOutAt! }
            ?? infos.min { $0.remaining < $1.remaining }
    }

    /// Short name of the window: "5 heures", "Semaine", "Semaine Opus".
    var shortTitle: String {
        switch q.windowMinutes {
        case 300: tr("5 heures", "5 hours")
        case 7 * 1440: tr("Semaine", "Week") + (q.scope.map { " " + $0 } ?? "")
        default: q.title
        }
    }
}

extension Store {
    /// Name of an AI inside a sentence.
    func spokenName(_ pid: String) -> String { pid == "claude" ? "Claude" : providerName(pid) }

    /// The quotas of an AI, the most urgent first.
    func urgentInfos(_ pid: String) -> [QuotaInfo] {
        let infos = quotas(for: pid).map { info($0) }
        guard let first = QuotaInfo.mostUrgent(infos) else { return [] }
        return [first] + infos.filter { $0.q.id != first.q.id }
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
