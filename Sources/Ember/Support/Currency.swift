import SwiftUI

/// The money amounts are shown in. Everything is counted and kept in dollars, the currency of the prices: only what is
/// written on screen is converted, at a rate the user types. Ember asks no website for it.
struct Currency: Equatable, Sendable {
    static let choiceKey = "currency", rateKey = "euroRate"
    static let dollar = Currency(), rates = 0.2...5.0

    /// Euros for one dollar, nil to stay in dollars.
    var euros: Double? = nil

    /// Set by tests instead of the saved setting.
    @TaskLocal static var forced: Currency?

    static var current: Currency {
        if let forced { return forced }
        let d = UserDefaults.standard
        return make(choice: d.string(forKey: choiceKey), rate: d.double(forKey: rateKey))
    }

    /// Stays in dollars until the rate makes sense.
    static func make(choice: String?, rate: Double) -> Currency {
        choice == "eur" && rates.contains(rate) ? Currency(euros: rate) : dollar
    }

    var symbol: String { euros == nil ? "$" : "€" }
    var code: String { euros == nil ? "USD" : "EUR" }

    func shown(_ dollars: Double) -> Double { dollars * (euros ?? 1) }
    func stored(_ shown: Double) -> Double { shown / (euros ?? 1) }

    /// Puts the sign and the decimal mark where the language wants them. `number` is written with a point.
    func write(_ number: String) -> String {
        Lang.french ? number.replacingOccurrences(of: ".", with: ",") + "\u{00A0}" + symbol : symbol + number
    }

    /// Amount typed in this currency, kept in dollars.
    func input(_ dollars: Binding<Double>) -> Binding<Double> {
        Binding { shown(dollars.wrappedValue) } set: { dollars.wrappedValue = stored($0) }
    }

    var field: FloatingPointFormatStyle<Double>.Currency {
        .currency(code: code).presentation(.narrow).precision(.fractionLength(0)).locale(Lang.locale)
    }
}

/// Dollars or euros, and the rate.
struct CurrencySettings: View {
    @EnvironmentObject var store: Store

    var body: some View {
        SettingsGroup(tr("Monnaie", "Currency"),
                      footer: tr("Ember n'interroge aucun site pour le taux : c'est toi qui l'écris, et tu le changes quand tu veux. Les prix des modèles et les exports CSV restent en dollars, comme chez les fournisseurs.",
                                 "Ember asks no website for the rate: you type it, and change it whenever you like. Model prices and CSV exports stay in dollars, as vendors give them.")) {
            SettingsRow(symbol: "eurosign.circle", title: tr("Afficher les montants en", "Show amounts in"),
                        detail: tr("Les calculs se font toujours en dollars.", "Everything is still counted in dollars.")) {
                Picker(tr("Afficher les montants en", "Show amounts in"), selection: store.$currency) {
                    Text(tr("Dollars ($)", "Dollars ($)")).tag("usd")
                    Text(tr("Euros (€)", "Euros (€)")).tag("eur")
                }
                .labelsHidden().fixedSize()
            }
            if store.currency == "eur" {
                SettingsRow(symbol: "arrow.left.arrow.right", title: tr("1 dollar vaut", "1 dollar is worth"), detail: Self.detail(store.euroRate)) {
                    HStack(spacing: 6) {
                        TextField(tr("Taux", "Rate"), value: store.$euroRate, format: .number.precision(.fractionLength(0...4)).locale(Lang.locale))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 80)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(tr("Euros pour un dollar", "Euros for one dollar"))
                        Text("€").foregroundStyle(EmberTokens.Colors.muted)
                    }
                }
            }
        }
    }

    static func detail(_ rate: Double) -> String {
        let c = Currency.make(choice: "eur", rate: rate)
        guard c.euros != nil else {
            return tr("Écris le taux du jour : tant qu'il manque, les montants restent en dollars.", "Type today's rate: until then, amounts stay in dollars.")
        }
        return tr("100 $ s'affichent ", "$100 shows as ") + c.write(String(format: "%.2f", c.shown(100))) + "."
    }
}
