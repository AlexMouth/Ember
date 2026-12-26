import AppKit
import SwiftUI

// MARK: - Données et prix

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
                return (.blue, "arrow.triangle.branch", tr("Prix de \(other)", "Price of \(other)"))
            }
            let suffix = entry(r.key).map { " · \($0)" } ?? ""
            switch r.source {
            case .custom: return (.purple, "pencil.circle.fill", tr("Personnalisé", "Custom") + suffix)
            case .modelsDev: return (.blue, "globe", "models.dev" + suffix)
            case .builtin: return (.teal, "shippingbox.fill", tr("Intégré à Ember", "Built into Ember") + suffix)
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
            tile(money(rows.reduce(0) { $0 + $1.cost }), allTime ? tr("Dépense totale", "Total spend") : tr("Dépense sur 30 jours", "Spend over 30 days"), .green)
            tile(compact(rows.reduce(0) { $0 + $1.tokens }), "Tokens", .blue)
            tile("\(rows.count)", rows.count > 1 ? tr("Modèles utilisés", "Models used") : tr("Modèle utilisé", "Model used"), .indigo)
            tile("\(unpriced.count + approx.count)", tr("Prix à vérifier", "Prices to check"), unpriced.isEmpty && approx.isEmpty ? .secondary : EmberTokens.Colors.warning)
        }

        SettingsGroup(title: tr("Prix des modèles utilisés", "Prices of models used"),
                      footer: tr("Prix en USD par million de tokens. Ordre de priorité : tes prix personnalisés, puis models.dev, puis les prix intégrés à Ember, puis le prix d'un modèle de la même famille (≈). Un modèle sans prix est compté 0 $. Les prix affichés sont les prix actuels : chaque usage est compté au prix connu de son jour. Certaines requêtes longues et le mode rapide de Claude coûtent plus cher : Ember en tient compte pour les modèles indiqués dans le README, sauf si tu as fixé leur prix.", "Prices in USD per million tokens. Priority order: your custom prices, then models.dev, then the prices built into Ember, then the price of a model from the same family (≈). A model with no price counts as $0. The prices shown are today's: each usage is counted at the price known on its day. Some long requests and Claude's fast mode cost more: Ember accounts for this for the models listed in the README, unless you set their price.")) {
            Picker(tr("Période", "Period"), selection: $flags.pricesAllTime) {
                Text(tr("30 jours", "30 days")).tag(false)
                Text(tr("Tout", "All")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } content: {
            if rows.isEmpty && store.records.isEmpty && store.refreshing {
                ProgressView(tr("Lecture des journaux…", "Reading logs…")).controlSize(.small)
                    .frame(maxWidth: .infinity).padding(20)
            } else if rows.isEmpty {
                Text(tr("Aucune consommation sur cette période.", "No usage in this period.")).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(20)
            } else {
                priceTable(rows)
            }
        }

        SettingsGroup(tr("Actualiser les prix", "Update prices"),
                      footer: tr("Ember télécharge la liste publique de models.dev, sans rien envoyer sur ton usage. Un nouveau prix s'applique à partir du jour où Ember l'a vu : les usages plus anciens gardent leur prix. Si tu désactives l'option, Ember garde les prix déjà connus.", "Ember downloads the public list from models.dev, without sending anything about your usage. A new price applies from the day Ember saw it: older usage keeps its price. If you turn this off, Ember keeps the prices it already knows.")) {
            SettingsRow(symbol: "clock.arrow.circlepath", tint: .blue, title: tr("Actualiser chaque jour", "Update every day"),
                        detail: tr("Sans attendre une nouvelle version d'Ember.", "Without waiting for a new version of Ember.")) {
                Toggle(tr("Actualiser les prix chaque jour", "Update prices every day"), isOn: store.$autoPrices).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.autoPrices) { _, on in if on { store.refreshPrices() } }
            }
            SettingsRow(symbol: "globe", tint: .blue, title: tr("Source des prix publics", "Public price source"),
                        detail: priceSourcesText) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
            SettingsRow(symbol: "calendar", tint: .blue, title: tr("Dernière vérification", "Last check"),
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
            SettingsRow(symbol: "pencil", tint: .purple, title: tr("Mes prix personnalisés", "My custom prices"),
                        detail: tr("pricing-overrides.json, dans le dossier de données d'Ember.", "pricing-overrides.json, in Ember's data folder.")) {
                Button(tr("Ouvrir…", "Open…")) {
                    if let u = Pricing.shared.ensureOverridesFile() { NSWorkspace.shared.open(u) }
                }
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: .purple, title: tr("Appliquer les modifications", "Apply changes"),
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
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color == .secondary ? .primary : color)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func priceTable(_ rows: [ModelPriceRow]) -> some View {
        let w: CGFloat = 60
        return Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 0) {
            GridRow {
                Text(tr("Modèle", "Model")).gridColumnAlignment(.leading)
                Text(tr("Entrée", "Input")); Text(tr("Sortie", "Output")); Text(tr("Cache lu", "Cache read")); Text(tr("Cache écrit", "Cache write")); Text(allTime ? tr("Coût", "Cost") : tr("Coût 30 j", "Cost 30d"))
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .padding(.vertical, 8)
            ForEach(rows) { r in
                Divider().gridCellUnsizedAxes(.horizontal)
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
                        Text(compact(r.tokens) + " tok").font(.caption).foregroundStyle(.secondary)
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
            .foregroundStyle(v == nil ? .tertiary : .primary)
            .help(tr("USD par million de tokens", "USD per million tokens"))
    }
}

// MARK: - Sources

struct SourcesPane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let list = store.all.providers.filter { $0.status != .notInstalled }
        SettingsGroup(title: tr("\(list.count) IA trouvée\(list.count > 1 ? "s" : "") sur ce Mac", "\(list.count) AI\(list.count > 1 ? "s" : "") found on this Mac"), footer: tr("Ember trouve seul les IA installées (applis, outils en ligne de commande, dossiers) et te prévient quand une nouvelle apparaît. Il lit leurs fichiers en lecture seule, directement sur ton Mac. Les IA « sans données » sont installées mais ne laissent aucun compteur lisible.", "Ember finds installed AIs on its own (apps, command-line tools, folders) and tells you when a new one appears. It reads their files read-only, right on your Mac. AIs marked “No data” are installed but leave no counter Ember can read."), accessory: {
            HStack(spacing: 8) {
                if store.refreshing { ProgressView().controlSize(.small) }
                else if let t = Discovery.lastSearch {
                    Text(tr("Recherche à \(t.formatted(date: .omitted, time: .shortened))", "Searched at \(t.formatted(date: .omitted, time: .shortened))"))
                        .font(.caption).foregroundStyle(.tertiary)
                }
                Button(tr("Rechercher maintenant", "Search now")) { store.searchAIs() }
                    .controlSize(.small).disabled(store.refreshing)
                    .help(tr("Ember cherche seul toutes les 10 minutes : applis, outils en ligne de commande et dossiers d'IA.", "Ember searches on its own every 10 minutes: apps, command-line tools and AI folders."))
            }
        }) {
            if list.isEmpty {
                Text(tr("Aucune IA détectée pour l'instant.", "No AI found yet.")).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
            }
            ForEach(list) { p in
                HStack(alignment: .top, spacing: 12) {
                    ProviderIcon(id: p.id, symbol: p.symbol, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(p.name).font(.body.weight(.medium))
                            if store.isNewAI(p.id) {
                                Text(tr("Nouvelle", "New")).font(.caption2.weight(.semibold)).foregroundStyle(EmberTokens.Colors.accent)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(EmberTokens.Colors.accent.opacity(0.14), in: Capsule())
                            }
                        }
                        if case .detectedNoData(let r) = p.status {
                            Text(r).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if let w = p.warning { WarningText(w) }
                        ForEach(p.paths, id: \.self) { path in
                            Text(path).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                    }
                    Spacer(minLength: 12)
                    switch p.status {
                    case .active(let n):
                        badge(tr("\(p.installed ? "Suivie" : "Historique conservé") · \(n) série\(n > 1 ? "s" : "")", "\(p.installed ? "Tracking" : "History kept") · \(n) series"), p.installed ? EmberTokens.Colors.success : .secondary)
                    case .detectedNoData:
                        badge(tr("Sans données", "No data"), .secondary)
                    case .notInstalled: EmptyView()
                    }
                    Toggle(tr("Afficher \(p.name)", "Show \(p.name)"), isOn: Binding { !store.hidden.providers.contains(p.id) }
                           set: { store.hide(provider: p.id, !$0) })
                        .labelsHidden().toggleStyle(.switch).help(tr("Afficher \(p.name)", "Show \(p.name)"))
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        ProjectGroupsGroup()
        DayNotesGroup()
        HiddenProjectsGroup()
        Text(tr("Ce qui est masqué est toujours lu et conservé, mais ne compte plus dans les totaux, les budgets ni l'export. Les quotas d'une IA masquée disparaissent aussi de la barre des menus et des alertes.", "Hidden items are still read and kept, but no longer count in totals, budgets or exports. A hidden AI's quotas also leave the menu bar and alerts."))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption.weight(.medium)).foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.opacity(0.12), in: Capsule())
            .fixedSize()
    }
}

// MARK: - À propos

struct AboutPane: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
            Text("Ember").font(.title.weight(.bold))
            Text(tr("Suivi local de la consommation de tes IA de développement", "Local tracking of your coding AIs’ usage")).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        SettingsGroup(tr("Mises à jour", "Updates"), footer: tr("Chaque mise à jour est vérifiée (signature Ed25519) avant d'être installée ; en cas d'échec, l'ancienne version est restaurée.", "Each update is checked (Ed25519 signature) before it is installed; if it fails, the previous version is restored.")) {
            UpdateRow().padding(.horizontal, 14).padding(.vertical, 12)
        }
        SettingsGroup(tr("Confidentialité", "Privacy")) {
            SettingsRow(symbol: "lock.shield", tint: .green, title: tr("Calculé sur ton Mac", "Computed on your Mac"),
                        detail: tr("Ember ne contacte que GitHub, pour ses mises à jour, et models.dev, pour les prix, sans envoyer tes données d'usage. Pour lire le quota Claude, il lance Claude Code, qui communique avec Anthropic.", "Ember only contacts GitHub, for its updates, and models.dev, for prices, without sending your usage data. To read the Claude quota, it runs Claude Code, which talks to Anthropic."))
            SettingsRow(symbol: "hand.wave", tint: .orange, title: tr("Présentation d'Ember", "Ember tour"),
                        detail: tr("Les écrans du premier lancement : tes IA, la barre des menus, les alertes, la flamme.", "The first-launch screens: your AIs, the menu bar, the alerts, the flame.")) {
                Button(tr("Revoir", "Show again")) { AppDelegate.current?.showWelcome() }
            }
            SettingsRow(symbol: "chevron.left.forwardslash.chevron.right", title: tr("Code source", "Source code")) {
                Link("GitHub", destination: URL(string: "https://github.com/AlexMouth/Ember")!)
            }
            SettingsRow(symbol: "dollarsign.circle", title: tr("Prix des modèles", "Model prices")) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
        }
    }
}

// MARK: - Danger zone

/// Destructive actions, set apart in a red-bordered box below everything else.
struct DangerZone: View {
    @ObservedObject var flags: SettingsFlags

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(tr("Zone de danger", "Danger zone"), systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(EmberTokens.Colors.danger)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "trash.fill").font(.system(size: 14)).foregroundStyle(EmberTokens.Colors.danger).frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Effacer les historiques et le cache", "Erase history and cache")).fontWeight(.medium)
                        Text(tr("Les courbes de quota des 35 derniers jours et la consommation des journaux supprimés seront perdues : elles ne peuvent pas être reconstruites.", "The quota curves of the last 35 days and the usage from deleted logs will be lost: they can’t be rebuilt."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Button(role: .destructive) { flags.resetTyped = ""; flags.confirmReset = true } label: {
                        Text(tr("Effacer…", "Erase…")).foregroundStyle(EmberTokens.Colors.danger)
                    }
                    .accessibilityHint(tr("Ouvre une confirmation avant d'effacer", "Opens a confirmation before erasing"))
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                if let done = flags.resetDone {
                    Divider().padding(.leading, 14)
                    Label(done ? tr("Effacé. Les fichiers sont dans la Corbeille si tu changes d'avis.", "Erased. The files are in the Trash if you change your mind.")
                               : tr("Certains fichiers n'ont pas pu être déplacés dans la Corbeille.", "Some files couldn’t be moved to the Trash."),
                          systemImage: done ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption).foregroundStyle(done ? Color.secondary : EmberTokens.Colors.danger)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EmberTokens.Colors.danger.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EmberTokens.Colors.danger.opacity(0.45), lineWidth: 1))
            Text(tr("Les journaux de tes IA ne sont jamais touchés : la consommation et les coûts de ceux qui existent encore se recalculent au prochain scan.", "Your AIs’ logs are never touched: usage and costs from the ones that still exist are recalculated at the next scan."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(.top, 12)
    }
}

/// Guard rail before erasing: says exactly what goes and what stays, offers an export first,
/// and only enables the button once the user has typed the confirmation word.
struct ResetConfirmSheet: View {
    static let word = tr("EFFACER", "ERASE")
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags
    @Environment(\.dismiss) private var dismiss

    private var matches: Bool {
        flags.resetTyped.trimmingCharacters(in: .whitespaces).uppercased() == Self.word
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30)).foregroundStyle(EmberTokens.Colors.danger)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Effacer les historiques ?", "Erase history?")).font(.title3.weight(.semibold))
                    Text(tr("Cette action ne peut pas être annulée depuis Ember.", "This can’t be undone from Ember."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                item("xmark.circle.fill", EmberTokens.Colors.danger, tr("Historique de quota (35 jours) : perdu, les courbes repartent de zéro.", "Quota history (35 days): lost, the curves start again from zero."))
                item("xmark.circle.fill", EmberTokens.Colors.danger, tr("Consommation des journaux supprimés (Claude Code, Codex, Gemini CLI, Mistral Vibe) : perdue, totaux et coûts baissent d'autant.", "Usage from deleted logs (Claude Code, Codex, Gemini CLI, Mistral Vibe): lost, totals and costs drop by that much."))
                item("arrow.clockwise.circle.fill", EmberTokens.Colors.warning, tr("Cache de lecture : reconstruit au prochain scan, qui sera plus long.", "Read cache: rebuilt at the next scan, which will take longer."))
                item("checkmark.circle.fill", EmberTokens.Colors.success, tr("Journaux de tes IA, réglages, prix personnalisés et historique des prix : conservés.", "Your AIs’ logs, settings, custom prices and price history: kept."))
                item("trash.circle.fill", .secondary, tr("Les fichiers (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) vont dans la Corbeille : tu peux encore les récupérer depuis le Finder.", "The files (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) go to the Trash: you can still get them back from the Finder."))
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))

            VStack(alignment: .leading, spacing: 6) {
                Text(.init(tr("Pour confirmer, tape **\(Self.word)** ci-dessous.", "To confirm, type **\(Self.word)** below."))).font(.callout)
                TextField(Self.word, text: $flags.resetTyped)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if matches { erase() } }
                    .accessibilityLabel(tr("Mot de confirmation", "Confirmation word"))
            }

            HStack {
                Button(tr("Exporter en CSV d'abord…", "Export as CSV first…")) { store.export(store.all.records) }
                Spacer()
                Button(tr("Annuler", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) { erase() } label: {
                    Text(tr("Effacer définitivement", "Erase for good"))
                }
                .buttonStyle(.borderedProminent).tint(EmberTokens.Colors.danger)
                .disabled(!matches)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private func item(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        Label {
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
    }

    private func erase() {
        flags.resetDone = store.resetHistory()
        dismiss()
    }
}
