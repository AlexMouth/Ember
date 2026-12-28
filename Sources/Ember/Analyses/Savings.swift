import SwiftUI

/// What the Claude subscription is worth this month: the use it paid for, at API prices, against its price.
struct SubscriptionValue: Equatable {
    let price: Double
    let spent: Double

    var saved: Double { spent - price }
    /// How many times its price the use is worth.
    var multiple: Double { price > 0 ? spent / price : 0 }
    var paysOff: Bool { saved > 0 }

    var sentence: String {
        paysOff ? tr("Ce mois-ci, ton abonnement t'a fait économiser \(money(saved)).", "This month, your subscription saved you \(money(saved)).")
                : tr("Ce mois-ci, ton usage vaut \(money(spent)) en API, moins que ton abonnement (\(money(price))).", "This month, your use is worth \(money(spent)) at API prices, less than your subscription (\(money(price))).")
    }
}

/// What a period would have cost with a cheaper model in place of the dearest ones. Indicative: the cheaper
/// model does not always do the same work.
struct ModelAdvice: Equatable {
    /// The model priced in place of the others, and its short name.
    static let cheaper = "claude-sonnet-5-5", cheaperName = "Sonnet"
    /// Below these, the advice is not worth showing.
    static let minimumSpend = 5.0, minimumShare = 0.1

    /// Spend on the dear models, and what it would have been with the cheaper one.
    var spent = 0.0
    var cheaper = 0.0
    /// The dear models used, by short family name (Opus, Fable).
    var families: [String] = []

    var saved: Double { spent - cheaper }
    var share: Double { spent > 0 ? saved / spent : 0 }
    var isWorthShowing: Bool { spent >= Self.minimumSpend && share >= Self.minimumShare }

    /// Opus and Fable cost more than Sonnet; Sonnet and Haiku are left alone.
    static func family(_ model: String) -> String? {
        let m = model.lowercased()
        guard m.contains("claude") || m.contains("opus") || m.contains("fable") else { return nil }
        return m.contains("opus") ? "Opus" : m.contains("fable") ? "Fable" : nil
    }

    /// Records priced twice: as they are, then as the cheaper model. A record the cheaper model would not make
    /// cheaper (or with no price) is left out.
    static func make(_ rs: [UsageRecord], cost: (UsageRecord) -> Double,
                     price: (UsageRecord) -> Double = { Pricing.shared.cost($0) }) -> ModelAdvice {
        var out = ModelAdvice()
        var families: Set<String> = []
        for r in rs {
            guard let family = family(r.model) else { continue }
            let now = cost(r)
            var other = r
            other.model = cheaper
            let then = price(other)
            guard now > 0, then > 0, then < now else { continue }
            out.spent += now
            out.cheaper += then
            families.insert(family)
        }
        out.families = families.sorted()
        return out
    }

    /// With a subscription, a cheaper model saves quota, not dollars: the monthly price stays the same.
    func sentence(onPlan: Bool) -> String {
        let names = families.joined(separator: tr(" et ", " and "))
        if onPlan {
            return tr("Avec \(Self.cheaperName) au lieu \(names.hasPrefix("O") ? "d'" : "de ")\(names), ces messages auraient pesé environ \(pct(share * 100)) de moins sur ton quota.",
                      "With \(Self.cheaperName) instead of \(names), these messages would have used about \(pct(share * 100)) less of your quota.")
        }
        return tr("Avec \(Self.cheaperName) au lieu \(names.hasPrefix("O") ? "d'" : "de ")\(names), cette dépense de \(money(spent)) aurait coûté \(money(cheaper)) (−\(pct(share * 100))).",
                  "With \(Self.cheaperName) instead of \(names), this \(money(spent)) of spend would have cost \(money(cheaper)) (−\(pct(share * 100)))." )
    }
}

extension Store {
    /// The Claude subscription against this month's Claude use, when its price is set.
    var subscriptionValue: SubscriptionValue? {
        guard subscriptionPrice > 0, !hidden.providers.contains("claude") else { return nil }
        let spent = totalCost(monthRecords.filter { $0.provider == "claude" })
        return SubscriptionValue(price: subscriptionPrice, spent: spent)
    }

    /// True when Claude is paid by subscription: its price is set, or Claude reports a quota.
    var claudeOnPlan: Bool { subscriptionPrice > 0 || quotas.contains { $0.provider == "claude" } }

    func modelAdvice(_ rs: [UsageRecord]) -> ModelAdvice {
        ModelAdvice.make(rs, cost: cost)
    }
}

// MARK: - Views

/// The subscription's worth this month, whatever the period and filters.
struct SubscriptionValueCard: View {
    let value: SubscriptionValue

    var body: some View {
        Section_(title: tr("Rentabilité de l'abonnement Claude", "Claude subscription value"), trailing: tr("Ce mois-ci", "This month")) {
            AnyView(VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: value.paysOff ? "checkmark.seal.fill" : "info.circle")
                        .foregroundStyle(value.paysOff ? EmberTokens.Colors.success : EmberTokens.Colors.muted).accessibilityHidden(true)
                    Text(value.sentence).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 18) {
                    fact(tr("Usage en équiv. API", "Use, API equiv."), money(value.spent))
                    fact(tr("Abonnement", "Subscription"), money(value.price))
                    if value.paysOff { fact(tr("Rapport", "Ratio"), "×" + decimal(value.multiple)) }
                }
            })
        }
        .accessibilityElement(children: .combine)
    }

    private func fact(_ title: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
            Text(v).font(.ember(22)).monospacedDigit()
        }
    }
}

/// How much a cheaper model would have saved over the period shown.
struct ModelAdviceCard: View {
    @EnvironmentObject var store: Store
    let advice: ModelAdvice

    var body: some View {
        Section_(title: tr("Conseil de modèle", "Model tip"), fold: "advice") {
            AnyView(HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "lightbulb").foregroundStyle(EmberTokens.Colors.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(advice.sentence(onPlan: store.claudeOnPlan)).font(.callout)
                    Text(tr("Indicatif : \(ModelAdvice.cheaperName) suffit pour beaucoup de tâches, pas pour toutes.", "Indicative: \(ModelAdvice.cheaperName) is enough for many tasks, not all."))
                        .emberCaption()
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine))
        }
    }
}
