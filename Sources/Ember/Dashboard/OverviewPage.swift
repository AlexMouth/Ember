import SwiftUI

struct OverviewPage: View {
    @EnvironmentObject var store: Store
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    var body: some View {
        let layout = HomeLayout(store.homeLayout)
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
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
            limits
        case .value:
            if let value = store.subscriptionValue { SubscriptionValueCard(value: value) }
        case .small:
            smallCards
        case .money:
            VStack(alignment: .leading, spacing: gridSpacing) {
                SplitRow(shares: [1.75, 1]) {
                    SpendChart(data: data, ui: ui, stacked: true, facts: SpendFacts.of(data, store: store, ui: ui, provider: nil))
                    Rankings.projects(store, ui, provider: nil, title: tr("Par projet", "By project"))
                }
                SplitRow(shares: [1, 1]) {
                    Rankings.models(store, ui, provider: nil, title: tr("Par modèle", "By model"))
                    MonthCard()
                }
            }
        case .analyses:
            AnalysesLinkCard { ui.sel = "analyses" }
        }
    }

    /// The most urgent quota of all, with the others beside it.
    @ViewBuilder var limits: some View {
        let all = Set(store.quotas.map(\.provider)).sorted().flatMap { store.urgentInfos($0) }
        if let first = QuotaInfo.mostUrgent(all) {
            let others = all.filter { $0.q.id != first.q.id && $0.q.scope == nil }.sorted { $0.remaining < $1.remaining }.prefix(3)
            let estimate = store.sessionEstimate
            if others.isEmpty && estimate == nil {
                PaceHero(info: first)
            } else {
                SplitRow(shares: [2.4, 1]) {
                    PaceHero(info: first)
                    GaugesCard(title: others.contains(where: \.willRunOut) ? tr("Les autres quotas", "The other quotas") : tr("Le reste va bien", "The rest is fine"),
                               infos: Array(others), estimate: estimate, named: true) { ui.sel = $0.q.provider }
                }
            }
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
        let count = [goal != nil, quiet != nil, !budgets.isEmpty, !aiBudgets.isEmpty].filter { $0 }.count
        if count > 0 {
            // A card on its own takes the whole width instead of leaving a hole next to it.
            LazyVGrid(columns: count == 1 ? Array(Self.twoColumns.prefix(1)) : Self.twoColumns, alignment: .leading, spacing: gridSpacing) {
                if let goal { MonthGoalCard(goal: goal, win: store.monthWin(rewards, goal: goal)) }
                if !budgets.isEmpty { ProjectBudgetsCard(budgets: budgets) }
                if !aiBudgets.isEmpty { ProjectBudgetsCard(budgets: aiBudgets, title: tr("Budgets par IA", "AI budgets")) }
                if let quiet { QuietDaysCard(quiet: quiet, rewards: rewards) }
            }
        }
    }
}

/// The month so far, against the budget when there is one, and where it should end.
struct MonthCard: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let spent = store.monthCost, budget = store.monthlyBudget, forecast = store.monthForecast
        let end = max(forecast.value, spent), whole = max(budget > 0 ? budget : end, 0.0001)
        let over = budget > 0 && end > budget
        Section_(title: tr("Ce mois-ci", "This month"), trailing: Self.daysLeft()) {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(money(spent)).font(.ember(32)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).rollingNumber(money(spent), amount: spent)
                    Text(budget > 0 ? tr("sur \(money(budget))", "of \(money(budget))") : tr("prévu : \(money(end))", "expected: \(money(end))"))
                        .font(.callout).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1)
                }
                LevelBar(value: spent / whole, colors: over ? EmberTokens.Colors.hotGauge : EmberTokens.Colors.gauge,
                         mark: budget > 0 ? min(end / whole, 1) : nil, height: 11)
                    .help(tr("Le trait marque la fin de mois prévue.", "The line marks the expected month end."))
                Text(HomeSummary.sentence(month: spent, lastMonth: HomeSummary.lastMonthSoFar(store.records, cost: store.cost), projection: end, budget: budget))
                    .font(.callout).foregroundStyle(over ? EmberTokens.Colors.danger : EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                if forecast.hasRange {
                    Text(tr("Fin de mois probable : entre \(money(forecast.low)) et \(money(forecast.high)).", "Likely month end: between \(money(forecast.low)) and \(money(forecast.high))."))
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                }
            })
        }
        .accessibilityElement(children: .combine)
    }

    static func daysLeft(now: Date = Date(), calendar cal: Calendar = .current) -> String {
        let n = (cal.range(of: .day, in: .month, for: now)?.count ?? 30) - cal.component(.day, from: now)
        return n == 0 ? tr("dernier jour", "last day") : tr("\(n) jour\(n > 1 ? "s" : "") restant\(n > 1 ? "s" : "")", "\(n) day\(n > 1 ? "s" : "") left")
    }
}
