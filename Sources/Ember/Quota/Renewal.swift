import Foundation

/// A reminder a few days before the Claude subscription renews, with what it was worth since the last renewal.
enum Renewal {
    /// Days before the renewal the reminder is sent.
    static let before = 3

    /// The renewal of the month of `d`, on `day` or the month's last day when shorter.
    static func date(day: Int, monthOf d: Date, cal: Calendar = .current) -> Date? {
        guard let month = cal.dateInterval(of: .month, for: d),
              let days = cal.range(of: .day, in: .month, for: d) else { return nil }
        return cal.date(byAdding: .day, value: min(day, days.count) - 1, to: month.start)
    }

    /// The next renewal, today included.
    static func next(day: Int, from now: Date, cal: Calendar = .current) -> Date? {
        guard day > 0 else { return nil }
        let today = cal.startOfDay(for: now)
        guard let this = date(day: day, monthOf: today, cal: cal) else { return nil }
        if this >= today { return this }
        return cal.date(byAdding: .month, value: 1, to: today).flatMap { date(day: day, monthOf: $0, cal: cal) }
    }

    /// The renewal one month before `renewal`.
    static func previous(_ renewal: Date, day: Int, cal: Calendar = .current) -> Date? {
        cal.date(byAdding: .month, value: -1, to: renewal).flatMap { date(day: day, monthOf: $0, cal: cal) }
    }

    static func daysLeft(to renewal: Date, from now: Date, cal: Calendar = .current) -> Int {
        cal.dateComponents([.day], from: cal.startOfDay(for: now), to: renewal).day ?? 0
    }

    /// What to do with the subscription.
    static func advice(_ v: SubscriptionValue) -> String {
        let m = v.multiple
        if m >= 4 && v.price < 200 {
            return tr("Garde-le. Si tu atteins souvent la limite, le forfait au-dessus peut valoir le coup.",
                      "Keep it. If you often hit the limit, the plan above may be worth it.")
        }
        if m >= 1 { return tr("Garde-le, il est rentable.", "Keep it, it pays off.") }
        if m >= 0.5 {
            return tr("Il est presque rentabilisé : garde-le si ton usage reste le même ou augmente.",
                      "It almost pays off: keep it if your use stays the same or grows.")
        }
        if v.price > 20 { return tr("Un forfait moins cher suffirait sans doute.", "A cheaper plan would likely be enough.") }
        return tr("À ce rythme, payer à l'usage (API) te coûterait moins cher.", "At this pace, paying per use (API) would cost you less.")
    }

    static func percent(_ v: SubscriptionValue) -> Int { Int((v.multiple * 100).rounded()) }

    static func when(_ days: Int) -> String {
        switch days {
        case ...0: tr("aujourd'hui", "today")
        case 1: tr("demain", "tomorrow")
        default: tr("dans \(days) jours", "in \(days) days")
        }
    }

    static func sentence(_ v: SubscriptionValue, renewal: Date, days: Int) -> String {
        let on: String = renewal.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.wide))
        let head: String = tr("Ton abonnement Claude (\(money(v.price))) se renouvelle \(when(days)), le \(on).",
                              "Your Claude subscription (\(money(v.price))) renews \(when(days)), on \(on).")
        let worth: String = tr(" Depuis le dernier renouvellement, ton usage vaut \(money(v.spent)) aux prix de l'API : rentabilisé à \(percent(v)) %.",
                               " Since the last renewal, your use is worth \(money(v.spent)) at API prices: \(percent(v))% paid off.")
        return head + worth + " " + advice(v)
    }
}

extension Store {
    /// What the subscription was worth since the last renewal, when its day and price are set.
    func renewalValue(now: Date = Date()) -> (value: SubscriptionValue, renewal: Date, days: Int)? {
        guard renewDay > 0, subscriptionPrice > 0, !hidden.providers.contains("claude"),
              let next = Renewal.next(day: renewDay, from: now), let last = Renewal.previous(next, day: renewDay) else { return nil }
        let from = Day.string(last)
        let spent = totalCost(records.filter { $0.provider == "claude" && $0.day >= from })
        return (SubscriptionValue(price: subscriptionPrice, spent: spent), next, Renewal.daysLeft(to: next, from: now))
    }

    /// Tells once, a few days before the subscription renews.
    func checkRenewal(now: Date = Date()) {
        guard let r = renewalValue(now: now), r.days <= Renewal.before else { return }
        let key = Day.string(r.renewal)
        guard renewSent != key else { return }
        alert(Notice(title: tr("Ember — renouvellement \(Renewal.when(r.days))", "Ember — renewal \(Renewal.when(r.days))"),
                     body: Renewal.sentence(r.value, renewal: r.renewal, days: r.days), id: "renew " + key, page: "claude")) {
            self.renewSent = key
        }
    }
}
