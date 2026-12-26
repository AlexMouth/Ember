import SwiftUI

/// A model whose public price changed, and what it did to the user's spend since.
struct PriceChange: Identifiable, Equatable {
    var model: String
    /// Local day the new price applies from, yyyy-MM-dd.
    var day: String
    var old: Price
    var new: Price
    /// Spend on this model while the new price was in force, and what it would have cost at the old one.
    var spent: Double
    var atOldPrice: Double
    var id: String { model + "|" + day }
    /// Positive when the change made the spend dearer.
    var effect: Double { spent - atOldPrice }
    /// Change of the output price, the one that weighs most, from −1 to +∞.
    var outputChange: Double { old.output > 0 ? new.output / old.output - 1 : 0 }
    var inputChange: Double { old.input > 0 ? new.input / old.input - 1 : 0 }

    /// Every change of the models used, newest first. `dated` gives the known prices of a model, oldest first.
    static func list(_ records: [UsageRecord], dated: (String) -> [DatedPrice]?,
                     cost: (UsageRecord, Price?) -> Double) -> [PriceChange] {
        let byModel = Dictionary(grouping: records.filter(\.needsPrice), by: \.model)
        var out: [PriceChange] = []
        for (model, recs) in byModel {
            guard let known = dated(model), known.count > 1 else { continue }
            for i in 1..<known.count {
                let from = known[i].from, until = i + 1 < known.count ? known[i + 1].from : nil
                let during = recs.filter { $0.day >= from && (until == nil || $0.day < until!) }
                out.append(PriceChange(model: model, day: from, old: known[i - 1].price, new: known[i].price,
                                       spent: during.reduce(0) { $0 + cost($1, known[i].price) },
                                       atOldPrice: during.reduce(0) { $0 + cost($1, known[i - 1].price) }))
            }
        }
        return out.sorted { ($0.day, $0.model) > ($1.day, $1.model) }
    }
}

extension Store {
    var priceChanges: [PriceChange] {
        let p = Pricing.shared
        return PriceChange.list(records, dated: { p.lookup($0).map(\.dated) }, cost: { p.cost($0, at: $1) })
    }
}

/// Overview: the latest price changes of the models used, and their effect on the spend.
struct PriceHistoryCard: View {
    let changes: [PriceChange]
    @StateObject private var more = Toggle_()
    private var all: Bool { more.on }
    static let shown = 4

    /// `@State` does not build here; a small object does the same.
    final class Toggle_: ObservableObject { @Published var on = false }

    var body: some View {
        let net = changes.reduce(0) { $0 + $1.effect }
        Section_(title: tr("Historique des prix", "Price history"),
                 trailing: tr("Effet total : ", "Total effect: ") + signedMoney(net), fold: "prices") {
            AnyView(VStack(alignment: .leading, spacing: 10) {
                ForEach(all ? changes : Array(changes.prefix(Self.shown))) { row($0) }
                if changes.count > Self.shown {
                    Button(all ? tr("Moins", "Less") : tr("Voir les \(changes.count) changements", "See all \(changes.count) changes")) { more.on.toggle() }
                        .buttonStyle(.link).font(.caption)
                }
                Text(tr("Ember applique chaque prix à partir de son jour : un changement ne modifie jamais le coût de ce qui a été fait avant.",
                        "Ember applies each price from its day on: a change never alters the cost of earlier usage."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            })
        }
    }

    func row(_ c: PriceChange) -> some View {
        let up = c.effect > 0.005 || (abs(c.effect) <= 0.005 && c.outputChange > 0)
        let input: String = tr("entrée ", "input ") + rate(c.old.input) + " → " + rate(c.new.input)
        let output: String = tr("sortie ", "output ") + rate(c.old.output) + " → " + rate(c.new.output)
        let detail: String = [dayText(c.day), input, output].joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: up ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .foregroundStyle(up ? EmberTokens.Colors.danger : EmberTokens.Colors.success).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(modelName(c.model)).font(.callout.weight(.medium)).lineLimit(1).help(c.model)
                Text(detail)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(c.spent > 0 ? signedMoney(c.effect) : "—").font(.callout.monospacedDigit().weight(.semibold))
                    .foregroundStyle(c.spent > 0 ? (up ? EmberTokens.Colors.danger : EmberTokens.Colors.success) : Color.secondary)
                Text(c.spent > 0 ? tr("sur \(money(c.spent)) dépensés depuis", "on \(money(c.spent)) spent since") : tr("pas utilisé depuis", "not used since"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Price per million tokens, as vendors give it.
    func rate(_ v: Double) -> String { inDollars(String(format: "%g", v)) }

    func dayText(_ day: String) -> String {
        guard let d = Day.date(day) else { return day }
        return d.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated).year())
    }
}

/// "+$1.20" or "−$0.80": money with its sign, "$0.00" when there is no effect.
func signedMoney(_ v: Double) -> String {
    if Discreet.hides { return Discreet.mask }
    if Currency.current.shown(abs(v)) < 0.005 { return money(0) }
    return (v > 0 ? "+" : "−") + money(abs(v))
}
