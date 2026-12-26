import SwiftUI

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
