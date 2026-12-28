import SwiftUI

struct ProviderPage: View {
    @EnvironmentObject var store: Store
    let id: String
    let data: [UsageRecord]
    @ObservedObject var ui: DashState
    @StateObject private var pick = QuotaPick()

    var body: some View {
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            quotas
            PriceNotice(data: data)
            SpendChart(data: data, ui: ui, stacked: false, provider: id, facts: SpendFacts.of(data, store: store, ui: ui, provider: id))
            if id == "claude", let value = store.subscriptionValue { SubscriptionValueCard(value: value) }
            let live = store.liveSessions.filter { $0.provider == id }
            if !live.isEmpty { LiveSessions(sessions: live) }
            SplitRow(shares: [1, 1, 1], breakpoint: 860) {
                Rankings.models(store, ui, provider: id, title: tr("Modèles", "Models"))
                Rankings.projects(store, ui, provider: id, title: tr("Projets", "Projects"))
                TokenBreakdown(data: data, tint: color(for: id))
            }
            if id == "claude" {
                let advice = store.modelAdvice(data)
                if advice.isWorthShowing { ModelAdviceCard(advice: advice) }
            }
            if SessionInfo.providers.contains(id) { SessionHistory(ui: ui, list: ui.sessions, provider: id) }
            let hourGrid = store.hourGrid(ui.filter(provider: id))
            if hourGrid.isWorthShowing { HourHeatmapCard(grid: hourGrid, tint: color(for: id)) }
        }
    }

    /// One curve, and every quota of this AI beside it.
    @ViewBuilder private var quotas: some View {
        let infos = store.urgentInfos(id)
        let estimate = id == "claude" ? store.sessionEstimate : nil
        if let shown = infos.first(where: { $0.q.id == pick.id }) ?? infos.first {
            if infos.count == 1 && estimate == nil {
                PaceHero(info: shown)
            } else {
                SplitRow(shares: [2.4, 1]) {
                    PaceHero(info: shown)
                    GaugesCard(title: tr("Tes quotas", "Your quotas"), infos: infos.sorted { $0.q.windowMinutes < $1.q.windowMinutes },
                               estimate: estimate, selected: shown.q.id) { pick.id = $0.q.id }
                }
            }
        } else {
            if id == "claude" || id == "codex" { QuotaMissing(provider: id) }
            if let estimate { GaugesCard(title: tr("Tes quotas", "Your quotas"), infos: [], estimate: estimate) }
        }
    }
}
