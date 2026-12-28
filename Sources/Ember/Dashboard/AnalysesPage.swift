import SwiftUI

/// Link from the home page to the analyses.
struct AnalysesLinkCard: View {
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line").font(.title3).foregroundStyle(EmberTokens.Colors.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Analyses", "Analyses")).font(EmberTokens.Typography.cardTitle)
                    Text(tr("Heures chères, coût par message, cache, semaines par projet, historique des prix",
                            "Costly hours, cost per message, cache, project weeks, price history"))
                        .font(.callout).foregroundStyle(EmberTokens.Colors.muted).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(EmberTokens.Colors.faint)
            }
            .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .emberCard()
    }
}

struct AnalysesPage: View {
    @EnvironmentObject var store: Store
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    var body: some View {
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            let hourGrid = store.hourGrid(ui.filter(provider: nil))
            let advice = store.modelAdvice(data)
            let perMessage = store.messageCosts(data)
            let cache = store.cacheSavings(data)
            let tools = ToolCost.rows(SessionInfo.matching(store.sessions, ui.filter(provider: nil)))
            let weeks = store.projectWeeks
            let priceChanges = store.priceChanges
            let groups: [ProjectGroups.Total] = store.projectGroups.isEmpty ? [] : store.groupTotals(data)
            let showGroups = groups.contains(where: { !$0.name.isEmpty })
            if hourGrid.isWorthShowing { HourHeatmapCard(grid: hourGrid, heading: true) }
            SplitRow(shares: [1, 1]) {
                if advice.isWorthShowing { ModelAdviceCard(advice: advice) }
                if !tools.isEmpty { ToolCostCard(rows: tools) }
            }
            if !perMessage.isEmpty { MessageCostCard(rows: perMessage) }
            if !weeks.isEmpty { ProjectWeeksCard(rows: weeks) }
            if showGroups { ProjectGroupsCard(totals: groups) }
            SplitRow(shares: [1, 1]) {
                if cache.isWorthShowing { CacheSavingsCard(savings: cache) }
                if !priceChanges.isEmpty { PriceHistoryCard(changes: priceChanges) }
            }
            let nothing = !showGroups && !hourGrid.isWorthShowing && !advice.isWorthShowing && perMessage.isEmpty && tools.isEmpty
                && !cache.isWorthShowing && weeks.isEmpty && priceChanges.isEmpty
            if nothing {
                Text(tr("Pas encore assez d'usage pour une analyse sur cette période.", "Not enough usage yet for an analysis over this period."))
                    .foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity, minHeight: 160).emberCard()
            }
        }
    }
}
