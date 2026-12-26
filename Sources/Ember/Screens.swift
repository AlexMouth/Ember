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
        missing.count == 1 ? tr("Total incomplet : 1 modèle sans prix", "Incomplete total: 1 model has no price")
                           : tr("Total incomplet : \(missing.count) modèles sans prix", "Incomplete total: \(missing.count) models have no price")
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
                        Label(gaps.shortText + tr(", compté\(gaps.missing.count > 1 ? "s" : "") \(Currency.current.write("0")) (", ", counted as \(Currency.current.write("0")) (") + gaps.missing.joined(separator: ", ") + ").",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(EmberTokens.Colors.warning)
                    }
                    if !gaps.approximate.isEmpty {
                        Label(tr("Prix approchés, d'après un modèle de la même famille : ", "Approximate prices, based on a model from the same family: ") + gaps.approximate.joined(separator: ", ") + ".",
                              systemImage: "equal.circle").foregroundStyle(.secondary)
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(tr("Voir les prix", "See prices")) { AppDelegate.current?.showSettings(.data) }.emberGlass()
            }
            .padding(14).emberCard(radius: 14)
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
        guard f.hasRange else { return budget.isEmpty ? tr("fin de mois", "end of month") : budget }
        return tr("\(money(f.low)) à \(money(f.high))", "\(money(f.low)) to \(money(f.high))") + (budget.isEmpty ? "" : " · " + budget)
    }

    var body: some View {
        let changes = store.changes(ui.period, model: ui.model, project: ui.project)
        let layout = HomeLayout(store.homeLayout)
        let summary = HomeSummary.sentence(month: store.monthCost, lastMonth: HomeSummary.lastMonthSoFar(store.records, cost: store.cost),
                                           projection: store.monthProjection, budget: store.monthlyBudget)
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            HomeSummaryLine(text: summary)
            Hero(caption: tr("Dépense équiv. API · ", "Spend, API equiv. · ") + ui.period.heroName,
                 value: money(store.totalCost(data)), amount: store.totalCost(data), change: changes?.cost, tint: EmberTokens.Colors.accent,
                 series: store.dailyCosts(data, period: ui.period),
                 facts: [
                    HeroFact(title: "Tokens", value: compact(store.totalTokens(data)), symbol: "circle.grid.2x2.fill", amount: Double(store.totalTokens(data)), change: changes?.tokens, tokens: TokenSplit.of(data)),
                    HeroFact(title: tr("Rythme", "Pace"), value: money(store.burnRate) + "/h", symbol: "speedometer", amount: store.burnRate, sub: tr("3 dernières heures", "last 3 hours")),
                    HeroFact(title: tr("Projection du mois", "Month projection"), value: money(store.monthProjection), symbol: "calendar", amount: store.monthProjection, sub: forecastSub),
                 ])
            PriceNotice(data: data)
            ForEach(layout.visible) { card in
                section(card).homeCardMenu(card, $store.homeLayout)
            }
            if !layout.hidden.isEmpty {
                HiddenCardsBar(hidden: layout.order.filter { layout.hidden.contains($0) }) {
                    var l = layout; l.hidden = []; store.homeLayout = l.text
                }
            }
        }
    }

    @ViewBuilder func section(_ card: HomeCard) -> some View {
        switch card {
        case .lookout:
            let items = store.lookout(data)
            if !items.isEmpty { LookoutCard(items: items) { ui.sel = "analyses" } }
        case .limits:
            let provs = Array(Set(store.quotas.map(\.provider))).sorted()
            if !provs.isEmpty {
                VStack(alignment: .leading, spacing: gridSpacing) {
                    PageHeading(title: tr("Limites des abonnements", "Subscription limits"), symbol: "gauge.with.dots.needle.50percent")
                    LazyVGrid(columns: Self.twoColumns, alignment: .leading, spacing: gridSpacing) {
                        ForEach(provs, id: \.self) { pid in
                            if let q = primaryQuota(store.quotas(for: pid)) {
                                QuotaPanel(info: store.info(q), height: 130)
                            }
                        }
                    }
                }
            }
        case .value:
            if let value = store.subscriptionValue { SubscriptionValueCard(value: value) }
        case .small:
            smallCards
        case .money:
            VStack(alignment: .leading, spacing: gridSpacing) {
                PageHeading(title: tr("Où part l'argent", "Where the money goes"), symbol: "chart.bar.xaxis")
                SpendChart(data: data, ui: ui, stacked: true)
                Rankings(ui: ui, provider: nil, models: tr("Par modèle", "By model"), projects: tr("Par projet", "By project"), tint: EmberTokens.Colors.accent)
            }
        case .analyses:
            AnalysesLinkCard { ui.sel = "analyses" }
        }
    }

    static let twoColumns = [GridItem(.flexible(), spacing: gridSpacing, alignment: .top), GridItem(.flexible(), spacing: gridSpacing, alignment: .top)]

    /// Goal, budgets, quiet days with their badges, two per row.
    @ViewBuilder var smallCards: some View {
        let rewards = store.rewards
        let goal = store.monthGoalStatus
        let quiet = store.quietDays
        let budgets = store.budgetsFollowed
        let aiBudgets = store.providerBudgetsFollowed
        if goal != nil || quiet != nil || !budgets.isEmpty || !aiBudgets.isEmpty {
            // A card on its own takes the whole width instead of leaving a hole next to it.
            let count = [goal != nil, quiet != nil, !budgets.isEmpty, !aiBudgets.isEmpty].filter { $0 }.count
            LazyVGrid(columns: count == 1 ? Array(Self.twoColumns.prefix(1)) : Self.twoColumns, alignment: .leading, spacing: gridSpacing) {
                if let goal { MonthGoalCard(goal: goal, win: store.monthWin(rewards, goal: goal)) }
                if !budgets.isEmpty { ProjectBudgetsCard(budgets: budgets) }
                if !aiBudgets.isEmpty { ProjectBudgetsCard(budgets: aiBudgets, title: tr("Budgets par IA", "AI budgets")) }
                if let quiet { QuietDaysCard(quiet: quiet, rewards: rewards) }
            }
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
