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
    if v == 0 { return "$0" }
    if v >= 1, v.rounded() == v { return String(format: "$%.0f", v) }
    let cents = v * 100
    return String(format: abs(cents - cents.rounded()) < 1e-9 ? "$%.2f" : "$%.3f", v)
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
            guard let r = result else { return (.red, "questionmark.circle.fill", "Sans prix : compté 0 $") }
            let short = r.key.split(separator: "/").last.map(String.init) ?? r.key
            if r.approximate { return (.orange, "equal.circle", "Approché : prix de \(short)") }
            if let other = r.billedAs?.split(separator: "/").last {
                return (.blue, "arrow.triangle.branch", "Prix de \(other)")
            }
            let suffix = entry(r.key).map { " · \($0)" } ?? ""
            switch r.source {
            case .custom: return (.purple, "pencil.circle.fill", "Personnalisé" + suffix)
            case .modelsDev: return (.blue, "globe", "models.dev" + suffix)
            case .builtin: return (.teal, "shippingbox.fill", "Intégré à Ember" + suffix)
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
            tile(money(rows.reduce(0) { $0 + $1.cost }), allTime ? "Dépense totale" : "Dépense sur 30 jours", .green)
            tile(compact(rows.reduce(0) { $0 + $1.tokens }), "Tokens", .blue)
            tile("\(rows.count)", rows.count > 1 ? "Modèles utilisés" : "Modèle utilisé", .indigo)
            tile("\(unpriced.count + approx.count)", "Prix à vérifier", unpriced.isEmpty && approx.isEmpty ? .secondary : .orange)
        }

        SettingsGroup(title: "Prix des modèles utilisés",
                      footer: "Prix en USD par million de tokens. Ordre de priorité : tes prix personnalisés, puis models.dev, puis les prix intégrés à Ember, puis le prix d'un modèle de la même famille (≈). Un modèle sans prix est compté 0 $. Les prix affichés sont les prix actuels : chaque usage est compté au prix connu de son jour. Certaines requêtes longues et le mode rapide de Claude coûtent plus cher : Ember en tient compte pour les modèles indiqués dans le README, sauf si tu as fixé leur prix.") {
            Picker("Période", selection: $flags.pricesAllTime) {
                Text("30 jours").tag(false)
                Text("Tout").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } content: {
            if rows.isEmpty && store.records.isEmpty && store.refreshing {
                ProgressView("Lecture des journaux…").controlSize(.small)
                    .frame(maxWidth: .infinity).padding(20)
            } else if rows.isEmpty {
                Text("Aucune consommation sur cette période.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(20)
            } else {
                priceTable(rows)
            }
        }

        SettingsGroup("Modifier les prix",
                      footer: "Format : {\"nom-du-modele\": [entrée, sortie, cache lu, cache écrit]}, en USD par million de tokens, nom insensible à la casse. « Cache écrit » est le prix d'un cache gardé 5 minutes : celui d'une heure en découle (× 1,6). Tes prix remplacent tous les autres.") {
            SettingsRow(symbol: "pencil", tint: .purple, title: "Mes prix personnalisés",
                        detail: "pricing-overrides.json, dans le dossier de données d'Ember.") {
                Button("Ouvrir…") {
                    if let u = Pricing.shared.ensureOverridesFile() { NSWorkspace.shared.open(u) }
                }
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: .purple, title: "Appliquer les modifications",
                        detail: !flags.pricesReloaded ? "Relit le fichier et recalcule tous les coûts."
                            : Pricing.shared.problems.isEmpty ? "Prix rechargés, coûts recalculés."
                            : "Fichier relu, avec des erreurs : coûts recalculés sans les prix ignorés.") {
                Button("Recharger") { store.reloadPrices(); flags.pricesReloaded = true }
            }
            let problems = Pricing.shared.problems
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(problems, id: \.self) { WarningText($0) }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            SettingsRow(symbol: "globe", tint: .blue, title: "Source des prix publics",
                        detail: priceSourcesText) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
        }

        SettingsGroup("Actualiser les prix",
                      footer: "Ember télécharge la liste publique de models.dev, sans rien envoyer sur ton usage. Un nouveau prix s'applique à partir du jour où Ember l'a vu : les usages plus anciens gardent leur prix. Si tu désactives l'option, Ember garde les prix déjà connus.") {
            SettingsRow(symbol: "clock.arrow.circlepath", tint: .blue, title: "Actualiser chaque jour",
                        detail: "Sans attendre une nouvelle version d'Ember.") {
                Toggle("Actualiser les prix chaque jour", isOn: store.$autoPrices).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.autoPrices) { _, on in if on { store.refreshPrices() } }
            }
            SettingsRow(symbol: "calendar", tint: .blue, title: "Dernière vérification",
                        detail: Pricing.shared.checked.date?.formatted(.relative(presentation: .named)).capitalizedFirst ?? "Jamais") {
                if store.pricesUpdating {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Actualiser") { store.refreshPrices(force: true) }
                }
            }
            if let problem = store.pricesProblem {
                WarningText(problem).padding(.horizontal, 14).padding(.vertical, 12)
            }
        }

        SettingsGroup("Fichiers") {
            SettingsRow(symbol: "folder", title: "Dossier de données", detail: "Historiques de quota, de consommation et de prix, cache et prix personnalisés.") {
                Button("Afficher dans le Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.support)) }
            }
            SettingsRow(symbol: "square.and.arrow.up", title: "Exporter la consommation", detail: "Un fichier CSV, pour la période, l'agent, le modèle et le projet de ton choix.") {
                Button("Exporter en CSV…") { flags.export = ExportOptions() }
            }
        }
        .sheet(item: $flags.export) { o in
            ExportSheet(options: o) { flags.export = nil }.environmentObject(store)
        }

        DangerZone(flags: flags)
    }

    private var priceSourcesText: String {
        let c = Pricing.shared.counts
        var t = "\(c[.modelsDev] ?? 0) modèles tarifés par models.dev"
        if let b = c[.builtin], b > 0 { t += ", \(b) par Ember" }
        if let u = c[.custom], u > 0 { t += ", \(u) par toi" }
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
                Text("Modèle").gridColumnAlignment(.leading)
                Text("Entrée"); Text("Sortie"); Text("Cache lu"); Text("Cache écrit"); Text(allTime ? "Coût" : "Coût 30 j")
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
            .help("USD par million de tokens")
    }
}

// MARK: - Sources

struct SourcesPane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let list = store.all.providers.filter { $0.status != .notInstalled }
        SettingsGroup(footer: "Ember lit ces fichiers en lecture seule, directement sur ton Mac. Les IA « sans données » sont installées mais ne laissent aucun compteur lisible.") {
            if list.isEmpty {
                Text("Aucune IA détectée pour l'instant.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
            }
            ForEach(list) { p in
                HStack(alignment: .top, spacing: 12) {
                    ProviderIcon(id: p.id, symbol: p.symbol, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.body.weight(.medium))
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
                        badge("\(p.installed ? "Suivie" : "Historique conservé") · \(n) série\(n > 1 ? "s" : "")", p.installed ? .green : .secondary)
                    case .detectedNoData:
                        badge("Sans données", .secondary)
                    case .notInstalled: EmptyView()
                    }
                    Toggle("Afficher \(p.name)", isOn: Binding { !store.hidden.providers.contains(p.id) }
                           set: { store.hide(provider: p.id, !$0) })
                        .labelsHidden().toggleStyle(.switch).help("Afficher \(p.name)")
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        HiddenProjectsGroup()
        Text("Ce qui est masqué est toujours lu et conservé, mais ne compte plus dans les totaux, les budgets ni l'export. Les quotas d'une IA masquée disparaissent aussi de la barre des menus et des alertes.")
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
            Text("Suivi local de la consommation de tes IA de développement").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        SettingsGroup("Mises à jour", footer: "Chaque mise à jour est vérifiée (signature Ed25519) avant d'être installée ; en cas d'échec, l'ancienne version est restaurée.") {
            UpdateRow().padding(.horizontal, 14).padding(.vertical, 12)
        }
        SettingsGroup("Confidentialité") {
            SettingsRow(symbol: "lock.shield", tint: .green, title: "Calculé sur ton Mac",
                        detail: "Ember ne contacte que GitHub, pour ses mises à jour, et models.dev, pour les prix, sans envoyer tes données d'usage. Pour lire le quota Claude, il lance Claude Code, qui communique avec Anthropic.")
            SettingsRow(symbol: "chevron.left.forwardslash.chevron.right", title: "Code source") {
                Link("GitHub", destination: URL(string: "https://github.com/AlexMouth/Ember")!)
            }
            SettingsRow(symbol: "dollarsign.circle", title: "Prix des modèles") {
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
            Label("Zone de danger", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "trash.fill").font(.system(size: 14)).foregroundStyle(.red).frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Effacer les historiques et le cache").fontWeight(.medium)
                        Text("Les courbes de quota des 35 derniers jours et la consommation des journaux supprimés seront perdues : elles ne peuvent pas être reconstruites.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Button(role: .destructive) { flags.resetTyped = ""; flags.confirmReset = true } label: {
                        Text("Effacer…").foregroundStyle(.red)
                    }
                    .accessibilityHint("Ouvre une confirmation avant d'effacer")
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                if let done = flags.resetDone {
                    Divider().padding(.leading, 14)
                    Label(done ? "Effacé. Les fichiers sont dans la Corbeille si tu changes d'avis."
                               : "Certains fichiers n'ont pas pu être déplacés dans la Corbeille.",
                          systemImage: done ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption).foregroundStyle(done ? Color.secondary : Color.red)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.red.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.red.opacity(0.45), lineWidth: 1))
            Text("Les journaux de tes IA ne sont jamais touchés : la consommation et les coûts de ceux qui existent encore se recalculent au prochain scan.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(.top, 12)
    }
}

/// Guard rail before erasing: says exactly what goes and what stays, offers an export first,
/// and only enables the button once the user has typed the confirmation word.
struct ResetConfirmSheet: View {
    static let word = "EFFACER"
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
                    .font(.system(size: 30)).foregroundStyle(.red)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Effacer les historiques ?").font(.title3.weight(.semibold))
                    Text("Cette action ne peut pas être annulée depuis Ember.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                item("xmark.circle.fill", .red, "Historique de quota (35 jours) : perdu, les courbes repartent de zéro.")
                item("xmark.circle.fill", .red, "Consommation des journaux supprimés (Claude Code, Codex, Gemini CLI) : perdue, totaux et coûts baissent d'autant.")
                item("arrow.clockwise.circle.fill", .orange, "Cache de lecture : reconstruit au prochain scan, qui sera plus long.")
                item("checkmark.circle.fill", .green, "Journaux de tes IA, réglages, prix personnalisés et historique des prix : conservés.")
                item("trash.circle.fill", .secondary, "Les fichiers (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) vont dans la Corbeille : tu peux encore les récupérer depuis le Finder.")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))

            VStack(alignment: .leading, spacing: 6) {
                Text("Pour confirmer, tape **\(Self.word)** ci-dessous.").font(.callout)
                TextField(Self.word, text: $flags.resetTyped)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if matches { erase() } }
                    .accessibilityLabel("Mot de confirmation")
            }

            HStack {
                Button("Exporter en CSV d'abord…") { store.export(store.all.records) }
                Spacer()
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) { erase() } label: {
                    Text("Effacer définitivement")
                }
                .buttonStyle(.borderedProminent).tint(.red)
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
