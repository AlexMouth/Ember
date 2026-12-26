import SwiftUI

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
            Hero(caption: store.providerName(id) + tr(" · dépense équiv. API · ", " · spend, API equiv. · ") + ui.period.heroName,
                 value: money(cost), amount: cost, change: changes?.cost, tint: color(for: id),
                 series: store.dailyCosts(data, period: ui.period),
                 facts: [
                    HeroFact(title: "Tokens", value: compact(tok), symbol: "circle.grid.2x2.fill", amount: Double(tok), sub: tr("entrée, sortie et cache", "input, output and cache"), change: changes?.tokens, tokens: TokenSplit.of(data)),
                    HeroFact(title: "Tokens / " + Currency.current.symbol, value: cost > 0 ? compact(Int(Double(tok) / Currency.current.shown(cost))) : "—", symbol: "scalemass.fill"),
                    HeroFact(title: tr("Modèles", "Models"), value: "\(models.count)", symbol: "cpu.fill"),
                 ])
            if infos.isEmpty {
                if id == "claude" || id == "codex" { QuotaMissing(provider: id) }
                if let estimate { SessionEstimatePanel(e: estimate) }
            } else {
                Section_(title: tr("Compte ", "Account ") + store.providerName(id)) {
                    AnyView(VStack(alignment: .leading, spacing: 10) {
                        let run = infos.first { $0.willRunOut }
                        let problem = id == "claude" ? store.liveProblem : nil
                        if run == nil, infos.contains(where: \.isStale) {
                            // No verdict from an old reading: say why, and offer the way back to real ones.
                            HStack(alignment: .firstTextBaseline) {
                                Label(tr("Relevé ancien : impossible de dire si les limites tiendront jusqu'au reset.", "Old reading: can't tell if the limits will last until the reset.")
                                      + (problem == nil ? "" : " " + store.liveStatus),
                                      systemImage: "clock.badge.exclamationmark")
                                    .font(.callout).foregroundStyle(EmberTokens.Colors.warning).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                if let problem {
                                    if problem == .failed {
                                        Button(tr("Réessayer", "Retry")) { store.retryLive() }.emberGlass().disabled(store.liveRetrying)
                                    } else {
                                        Button(problem.fixTitle) { problem.fix() }.emberGlass()
                                    }
                                }
                            }
                        } else {
                            Label(run == nil ? tr("Dans les clous. Au rythme actuel, les limites tiennent jusqu'au reset.", "On track. At the current pace, the limits will last until the reset.")
                                             : tr("Attention : au rythme actuel, « \(run!.q.title) » sera épuisée avant le reset.", "Warning: at the current pace, “\(run!.q.title)” will run out before the reset."),
                                  systemImage: run == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(run == nil ? EmberTokens.Colors.success : EmberTokens.Colors.danger)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)], spacing: gridSpacing) {
                            if let estimate { SessionEstimatePanel(e: estimate) }
                            ForEach(infos, id: \.q.id) { QuotaPanel(info: $0, height: 150) }
                        }
                    })
                }
            }
            if id == "claude", let value = store.subscriptionValue { SubscriptionValueCard(value: value) }
            let live = store.liveSessions.filter { $0.provider == id }
            if !live.isEmpty { LiveSessions(sessions: live, showModel: true) }
            PriceNotice(data: data)
            PageHeading(title: tr("Où part l'argent", "Where the money goes"), symbol: "chart.bar.xaxis", tint: color(for: id))
            SpendChart(data: data, ui: ui, stacked: false, provider: id)
            Rankings(ui: ui, provider: id, models: tr("Modèles", "Models"), projects: tr("Projets", "Projects"), tint: color(for: id))
            if id == "claude" {
                let advice = store.modelAdvice(data)
                if advice.isWorthShowing { ModelAdviceCard(advice: advice) }
            }
            TokenBreakdown(data: data)
            let hourGrid = store.hourGrid(ui.filter(provider: id))
            if hourGrid.isWorthShowing { HourHeatmapCard(grid: hourGrid, tint: color(for: id)) }
            if SessionInfo.providers.contains(id) { SessionHistory(ui: ui, list: ui.sessions, provider: id) }
        }
    }
}
