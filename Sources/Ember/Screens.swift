import Charts
import SwiftUI

// MARK: - Pages

/// Models whose price is unknown (counted as $0) or taken from a model of the same family.
struct PriceGaps: Equatable {
    var missing: [String] = []
    var approximate: [String] = []

    init(_ records: [UsageRecord], lookup: (String) -> PriceResult? = { Pricing.shared.lookup($0) }) {
        for model in Set(records.filter(\.needsPrice).map(\.model)).sorted() {
            if let found = lookup(model) {
                if found.approximate { approximate.append(model) }
            } else {
                missing.append(model)
            }
        }
    }

    var shortText: String {
        missing.count == 1 ? "Total incomplet : 1 modèle sans prix" : "Total incomplet : \(missing.count) modèles sans prix"
    }
}

/// Says under the totals which models make them incomplete or approximate, with a way to set their price.
struct PriceNotice: View {
    let data: [UsageRecord]

    var body: some View {
        let gaps = PriceGaps(data)
        if !gaps.missing.isEmpty || !gaps.approximate.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if !gaps.missing.isEmpty {
                        Label(gaps.shortText + ", compté\(gaps.missing.count > 1 ? "s" : "") 0 $ (" + gaps.missing.joined(separator: ", ") + ").",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if !gaps.approximate.isEmpty {
                        Label("Prix approchés, d'après un modèle de la même famille : " + gaps.approximate.joined(separator: ", ") + ".",
                              systemImage: "equal.circle").foregroundStyle(.secondary)
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Voir les prix") { AppDelegate.current?.showSettings(.data) }.emberGlass()
            }
            .padding(14).card(radius: 14)
        }
    }
}

struct OverviewPage: View {
    @EnvironmentObject var store: Store
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    /// The likely range when there is one, then the budget.
    var forecastSub: String {
        let f = store.monthForecast
        let budget = store.monthlyBudget > 0 ? "budget \(money(store.monthlyBudget))" : ""
        guard f.hasRange else { return budget.isEmpty ? "fin de mois" : budget }
        return "\(money(f.low)) à \(money(f.high))" + (budget.isEmpty ? "" : " · " + budget)
    }

    var body: some View {
        let changes = store.changes(ui.period, model: ui.model, project: ui.project)
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            HStack(spacing: gridSpacing) {
                Tile(title: "Dépense (équiv. API)", value: money(store.totalCost(data)), change: changes?.cost)
                Tile(title: "Tokens", value: compact(store.totalTokens(data)), tint: .blue, change: changes?.tokens)
                Tile(title: "Rythme", value: money(store.burnRate) + "/h", sub: "3 dernières heures", tint: .red)
                Tile(title: "Projection du mois", value: money(store.monthProjection), sub: forecastSub, tint: .purple)
            }
            PriceNotice(data: data)
            let provs = Array(Set(store.quotas.map(\.provider))).sorted()
            if !provs.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)],
                          alignment: .leading, spacing: gridSpacing) {
                    ForEach(provs, id: \.self) { pid in
                        if let q = primaryQuota(store.quotas(for: pid)) {
                            QuotaPanel(info: store.info(q), height: 130)
                        }
                    }
                }
            }
            let budgets = store.budgetsFollowed
            if !budgets.isEmpty { ProjectBudgetsCard(budgets: budgets) }
            SpendChart(data: data, ui: ui, stacked: true)
            Rankings(ui: ui, provider: nil, models: "Par modèle", projects: "Par projet", tint: .orange)
        }
    }
}

struct ProviderPage: View {
    @EnvironmentObject var store: Store
    let id: String
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    var body: some View {
        let qs = store.quotas(for: id)
        let infos = qs.map { store.info($0) }
        let estimate = id == "claude" ? store.sessionEstimate : nil
        let cost = store.totalCost(data), tok = store.totalTokens(data)
        let models = store.breakdown(data, by: \.model)
        let changes = store.changes(ui.period, provider: id, model: ui.model, project: ui.project)
        return VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            if infos.isEmpty {
                if id == "claude" || id == "codex" { QuotaMissing(provider: id) }
                if let estimate { SessionEstimatePanel(e: estimate) }
            } else {
                Section_(title: "Compte " + store.providerName(id)) {
                    AnyView(VStack(alignment: .leading, spacing: 10) {
                        let run = infos.first { $0.willRunOut }
                        let problem = id == "claude" ? store.liveProblem : nil
                        if run == nil, infos.contains(where: \.isStale) {
                            // No verdict from an old reading: say why, and offer the way back to real ones.
                            HStack(alignment: .firstTextBaseline) {
                                Label("Relevé ancien : impossible de dire si les limites tiendront jusqu'au reset."
                                      + (problem == nil ? "" : " " + store.liveStatus),
                                      systemImage: "clock.badge.exclamationmark")
                                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                if let problem {
                                    if problem == .failed {
                                        Button("Réessayer") { store.retryLive() }.emberGlass().disabled(store.liveRetrying)
                                    } else {
                                        Button(problem.fixTitle) { problem.fix() }.emberGlass()
                                    }
                                }
                            }
                        } else {
                            Label(run == nil ? "Dans les clous. Au rythme actuel, les limites tiennent jusqu'au reset."
                                             : "Attention : au rythme actuel, « \(run!.q.title) » sera épuisée avant le reset.",
                                  systemImage: run == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(run == nil ? Color.green : Color.red)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)], spacing: gridSpacing) {
                            if let estimate { SessionEstimatePanel(e: estimate) }
                            ForEach(infos, id: \.q.id) { QuotaPanel(info: $0, height: 150) }
                        }
                    })
                }
            }
            HStack(spacing: gridSpacing) {
                Tile(title: "Dépense totale", value: money(cost), sub: "valeur équivalent API", tint: color(for: id), change: changes?.cost)
                Tile(title: "Tokens", value: compact(tok), sub: "entrée, sortie et cache", tint: .blue, change: changes?.tokens)
                Tile(title: "Tokens / $", value: cost > 0 ? compact(Int(Double(tok) / cost)) : "—", tint: .green)
                Tile(title: "Modèles", value: "\(models.count)", tint: .purple)
            }
            PriceNotice(data: data)
            SpendChart(data: data, ui: ui, stacked: false, provider: id)
            Rankings(ui: ui, provider: id, models: "Modèles", projects: "Projets", tint: color(for: id))
            TokenBreakdown(data: data)
            if SessionInfo.providers.contains(id) { SessionHistory(ui: ui, list: ui.sessions, provider: id) }
        }
    }
}
