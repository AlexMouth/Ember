import AppKit
import SwiftUI

/// One model actually used, with the price Ember applies to it.
struct ModelPriceRow: Identifiable {
    let model: String
    var tokens = 0
    var cost = 0.0
    var providers: Set<String> = []
    var price: PriceResult?
    var id: String { model }

    /// Groups records by model, most expensive first.
    static func rows(_ rs: [UsageRecord], cost: (UsageRecord) -> Double) -> [ModelPriceRow] {
        var acc: [String: ModelPriceRow] = [:]
        for r in rs where r.needsPrice {
            acc[r.model, default: ModelPriceRow(model: r.model)].tokens += r.totalTokens
            acc[r.model]!.cost += cost(r)
            acc[r.model]!.providers.insert(r.provider)
        }
        return acc.values.map { var v = $0; v.price = Pricing.shared.lookup(v.model); return v }
            .sorted { ($0.cost, $0.tokens, $1.model) > ($1.cost, $1.tokens, $0.model) }
    }
}

/// USD per million tokens, short: $15, $3.75, $0.30, $0.075.
func perMillion(_ v: Double) -> String {
    if v == 0 { return inDollars("0") }
    if v >= 1, v.rounded() == v { return inDollars(String(format: "%.0f", v)) }
    let cents = v * 100
    return inDollars(String(format: "%.\(abs(cents - cents.rounded()) < 1e-9 ? 2 : 3)f", v))
}

/// Badge describing where a model's price comes from.
struct PriceOrigin: View {
    let model: String
    let result: PriceResult?

    /// Table key without its vendor prefix, shown only when it differs from the model name.
    private func entry(_ key: String) -> String? {
        let short = key.split(separator: "/").last.map(String.init) ?? key
        let m = model.lowercased()
        return m == short || m.hasPrefix(short + "-20") || m == short + "[1m]" ? nil : short
    }

    var body: some View {
        let (c, s, t): (Color, String, String) = {
            guard let r = result else { return (EmberTokens.Colors.danger, "questionmark.circle.fill", tr("Sans prix : compté 0 $", "No price: counted as $0")) }
            let short = r.key.split(separator: "/").last.map(String.init) ?? r.key
            if r.approximate { return (EmberTokens.Colors.warning, "equal.circle", tr("Approché : prix de \(short)", "Approximate: price of \(short)")) }
            if let other = r.billedAs?.split(separator: "/").last {
                return (EmberTokens.Colors.info, "arrow.triangle.branch", tr("Prix de \(other)", "Price of \(other)"))
            }
            let suffix = entry(r.key).map { " · \($0)" } ?? ""
            switch r.source {
            case .custom: return (EmberTokens.Colors.info, "pencil.circle.fill", tr("Personnalisé", "Custom") + suffix)
            case .modelsDev: return (EmberTokens.Colors.info, "globe", "models.dev" + suffix)
            case .builtin: return (EmberTokens.Colors.info, "shippingbox.fill", tr("Intégré à Ember", "Built into Ember") + suffix)
            }
        }()
        Label { Text(t).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: s) }
            .font(.caption).foregroundStyle(c)
    }
}

struct DataPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags
    private var allTime: Bool { flags.pricesAllTime }

    var body: some View {
        let recs = allTime ? store.records : store.filtered(.month)
        let rows = ModelPriceRow.rows(recs, cost: store.cost)
        let unpriced = rows.filter { $0.price == nil && $0.tokens > 0 }
        let approx = rows.filter { $0.price?.approximate == true }

        HStack(spacing: 10) {
            tile(money(rows.reduce(0) { $0 + $1.cost }), allTime ? tr("Dépense totale", "Total spend") : tr("Dépense sur 30 jours", "Spend over 30 days"), .primary)
            tile(compact(rows.reduce(0) { $0 + $1.tokens }), "Tokens", .primary)
            tile("\(rows.count)", rows.count > 1 ? tr("Modèles utilisés", "Models used") : tr("Modèle utilisé", "Model used"), .primary)
            tile("\(unpriced.count + approx.count)", tr("Prix à vérifier", "Prices to check"), unpriced.isEmpty && approx.isEmpty ? .primary : EmberTokens.Colors.warning)
        }

        SettingsGroup(title: tr("Prix des modèles utilisés", "Prices of models used"),
                      footer: tr("Prix en USD par million de tokens. Ordre de priorité : tes prix personnalisés, puis models.dev, puis les prix intégrés à Ember, puis le prix d'un modèle de la même famille (≈). Un modèle sans prix est compté 0 $. Les prix affichés sont les prix actuels : chaque usage est compté au prix connu de son jour. Certaines requêtes longues et le mode rapide de Claude coûtent plus cher : Ember en tient compte pour les modèles indiqués dans le README, sauf si tu as fixé leur prix.", "Prices in USD per million tokens. Priority order: your custom prices, then models.dev, then the prices built into Ember, then the price of a model from the same family (≈). A model with no price counts as $0. The prices shown are today's: each usage is counted at the price known on its day. Some long requests and Claude's fast mode cost more: Ember accounts for this for the models listed in the README, unless you set their price.")) {
            PillPicker(title: tr("Période", "Period"), options: [false, true], selection: $flags.pricesAllTime, compact: true) {
                $0 ? tr("Tout", "All") : tr("30 jours", "30 days")
            }
        } content: {
            if rows.isEmpty && store.records.isEmpty && store.refreshing {
                ProgressView(tr("Lecture des journaux…", "Reading logs…")).controlSize(.small)
                    .frame(maxWidth: .infinity).padding(20)
            } else if rows.isEmpty {
                Text(tr("Aucune consommation sur cette période.", "No usage in this period.")).foregroundStyle(EmberTokens.Colors.muted)
                    .frame(maxWidth: .infinity).padding(20)
            } else {
                priceTable(rows)
            }
        }

        SettingsGroup(tr("Actualiser les prix", "Update prices"),
                      footer: tr("Ember télécharge la liste publique de models.dev, sans rien envoyer sur ton usage. Un nouveau prix s'applique à partir du jour où Ember l'a vu : les usages plus anciens gardent leur prix. Si tu désactives l'option, Ember garde les prix déjà connus.", "Ember downloads the public list from models.dev, without sending anything about your usage. A new price applies from the day Ember saw it: older usage keeps its price. If you turn this off, Ember keeps the prices it already knows.")) {
            SettingsRow(symbol: "clock.arrow.circlepath", tint: EmberTokens.Colors.accent, title: tr("Actualiser chaque jour", "Update every day"),
                        detail: tr("Sans attendre une nouvelle version d'Ember.", "Without waiting for a new version of Ember.")) {
                Toggle(tr("Actualiser les prix chaque jour", "Update prices every day"), isOn: store.$autoPrices).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.autoPrices) { _, on in if on { store.refreshPrices() } }
            }
            SettingsRow(symbol: "globe", tint: EmberTokens.Colors.accent, title: tr("Source des prix publics", "Public price source"),
                        detail: priceSourcesText) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
            SettingsRow(symbol: "calendar", tint: EmberTokens.Colors.accent, title: tr("Dernière vérification", "Last check"),
                        detail: Pricing.shared.checked.date?.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale)).capitalizedFirst ?? tr("Jamais", "Never")) {
                if store.pricesUpdating {
                    ProgressView().controlSize(.small)
                } else {
                    Button(tr("Actualiser", "Update")) { store.refreshPrices(force: true) }
                }
            }
            if let problem = store.pricesProblem {
                WarningText(problem).padding(.horizontal, 14).padding(.vertical, 12)
            }
        }

        SettingsGroup(tr("Modifier les prix", "Edit prices"),
                      footer: tr("Format : {\"nom-du-modele\": [entrée, sortie, cache lu, cache écrit]}, en USD par million de tokens, nom insensible à la casse. « Cache écrit » est le prix d'un cache gardé 5 minutes : celui d'une heure en découle (× 1,6). Tes prix remplacent tous les autres.", "Format: {\"model-name\": [input, output, cache read, cache write]}, in USD per million tokens, name not case-sensitive. “Cache write” is the price of a cache kept 5 minutes: the 1-hour one follows from it (× 1.6). Your prices replace all others.")) {
            SettingsRow(symbol: "pencil", tint: EmberTokens.Colors.accent, title: tr("Mes prix personnalisés", "My custom prices"),
                        detail: tr("pricing-overrides.json, dans le dossier de données d'Ember.", "pricing-overrides.json, in Ember's data folder.")) {
                Button(tr("Ouvrir…", "Open…")) {
                    if let u = Pricing.shared.ensureOverridesFile() { NSWorkspace.shared.open(u) }
                }
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: EmberTokens.Colors.accent, title: tr("Appliquer les modifications", "Apply changes"),
                        detail: !flags.pricesReloaded ? tr("Relit le fichier et recalcule tous les coûts.", "Reads the file again and recalculates all costs.")
                            : Pricing.shared.problems.isEmpty ? tr("Prix rechargés, coûts recalculés.", "Prices reloaded, costs recalculated.")
                            : tr("Fichier relu, avec des erreurs : coûts recalculés sans les prix ignorés.", "File read again, with errors: costs recalculated without the ignored prices.")) {
                Button(tr("Recharger", "Reload")) { store.reloadPrices(); flags.pricesReloaded = true }
            }
            let problems = Pricing.shared.problems
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(problems, id: \.self) { WarningText($0) }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }

        SettingsGroup(tr("Fichiers", "Files")) {
            SettingsRow(symbol: "folder", title: tr("Dossier de données", "Data folder"), detail: tr("Historiques de quota, de consommation et de prix, cache et prix personnalisés.", "Quota, usage and price history, cache and custom prices.")) {
                Button(tr("Afficher dans le Finder", "Show in Finder")) { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.support)) }
            }
            if store.historyUnsaved {
                WarningText(SaveProblem.history).padding(.horizontal, 14).padding(.vertical, 12)
            }
            SettingsRow(symbol: "square.and.arrow.up", title: tr("Exporter la consommation", "Export usage"), detail: tr("Un fichier CSV, pour la période, l'agent, le modèle et le projet de ton choix.", "A CSV file, for the period, agent, model and project you choose.")) {
                Button(tr("Exporter en CSV…", "Export as CSV…")) { flags.export = ExportOptions() }
            }
            SettingsRow(symbol: "doc.richtext", title: tr("Rapport du mois", "Monthly report"), detail: tr("Une page PDF : total, jours, IA, projets et modèles, rentabilité de l'abonnement.", "A one-page PDF: total, days, AIs, projects and models, subscription value.")) {
                MonthPDFMenu { Text(tr("Créer le PDF…", "Make the PDF…")) }.fixedSize()
            }
            SettingsRow(symbol: "externaldrive.badge.checkmark", title: tr("Sauvegarde des réglages", "Settings backup"), detail: tr("Budgets, alertes, barre des menus, éléments masqués et prix personnalisés, dans un fichier. Pour les garder ou les reprendre sur un autre Mac.", "Budgets, alerts, menu bar, hidden items and custom prices, in one file. To keep them or bring them to another Mac.")) {
                HStack {
                    Button(tr("Restaurer…", "Restore…")) { store.importSettings() }
                    Button(tr("Sauvegarder…", "Save…")) { store.exportSettings() }
                }
            }
        }
        .sheet(item: $flags.export) { o in
            ExportSheet(options: o) { flags.export = nil }.environmentObject(store)
        }

        DangerZone(flags: flags)
    }

    private var priceSourcesText: String {
        let c = Pricing.shared.counts
        var t = tr("\(c[.modelsDev] ?? 0) modèles tarifés par models.dev", "\(c[.modelsDev] ?? 0) models priced by models.dev")
        if let b = c[.builtin], b > 0 { t += tr(", \(b) par Ember", ", \(b) by Ember") }
        if let u = c[.custom], u > 0 { t += tr(", \(u) par toi", ", \(u) by you") }
        return t + "."
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ember(22)).monospacedDigit().foregroundStyle(color == .primary ? EmberTokens.Colors.ink : color)
            Text(label).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .emberCard(radius: EmberTokens.cornerRadius)
    }

    private func priceTable(_ rows: [ModelPriceRow]) -> some View {
        let w: CGFloat = 60
        return Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 0) {
            GridRow {
                Text(tr("Modèle", "Model")).gridColumnAlignment(.leading)
                Text(tr("Entrée", "Input")); Text(tr("Sortie", "Output")); Text(tr("Cache lu", "Cache read")); Text(tr("Cache écrit", "Cache write")); Text(allTime ? tr("Coût", "Cost") : tr("Coût 30 j", "Cost 30d"))
            }
            .font(.caption.weight(.medium)).foregroundStyle(EmberTokens.Colors.muted)
            .padding(.vertical, 8)
            ForEach(rows) { r in
                Hairline().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            ForEach(r.providers.sorted(), id: \.self) { id in
                                if let p = store.all.providers.first(where: { $0.id == id }) {
                                    ProviderIcon(id: p.id, symbol: p.symbol, size: 14, spoken: p.name).help(p.name)
                                }
                            }
                            Text(r.model).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        PriceOrigin(model: r.model, result: r.price)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        price(r.price?.price.input)
                        price(r.price?.price.output)
                        price(r.price?.price.cacheRead)
                        price(r.price?.price.cacheWrite)
                    }
                    .frame(width: w, alignment: .trailing)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(money(r.cost)).font(.callout.weight(.semibold))
                        Text(compact(r.tokens) + " tok").font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    }
                    .frame(width: 70, alignment: .trailing)
                }
                .monospacedDigit()
                .padding(.vertical, 8)
                .opacity(r.price == nil ? 0.75 : 1)
            }
        }
        .padding(.horizontal, 14)
    }

    private func price(_ v: Double?) -> some View {
        Text(v.map(perMillion) ?? "—").font(.callout)
            .foregroundStyle(v == nil ? EmberTokens.Colors.faint : EmberTokens.Colors.ink)
            .help(tr("USD par million de tokens", "USD per million tokens"))
    }
}
