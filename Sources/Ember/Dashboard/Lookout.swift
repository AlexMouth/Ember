import SwiftUI

/// One piece of advice or one warning, with the money it could save when that can be said.
struct LookoutItem: Identifiable, Equatable {
    var id: String
    var symbol: String
    var title: String
    var detail: String
    var saving: Double? = nil
    /// Warnings come before advice that saves nothing.
    var urgent = false

    /// Warnings first, then the biggest savings, then the rest in their order.
    static func sorted(_ items: [LookoutItem]) -> [LookoutItem] {
        items.enumerated().sorted { a, b in
            if a.element.urgent != b.element.urgent { return a.element.urgent }
            let sa = a.element.saving ?? -1, sb = b.element.saving ?? -1
            if sa != sb { return sa > sb }
            return a.offset < b.offset
        }.map(\.element)
    }
}

extension Store {
    /// Everything worth a look on the home page, gathered in one list.
    func lookout(_ data: [UsageRecord]) -> [LookoutItem] {
        var items: [LookoutItem] = []
        if historyUnsaved { items.append(LookoutItem(id: "save-history", symbol: "externaldrive.badge.exclamationmark", title: SaveProblem.title, detail: SaveProblem.history, urgent: true)) }
        if alertLogUnsaved { items.append(LookoutItem(id: "save-alerts", symbol: "externaldrive.badge.exclamationmark", title: SaveProblem.title, detail: SaveProblem.alertLog, urgent: true)) }
        for q in quotas {
            let info = info(q)
            if info.willRunOut {
                items.append(LookoutItem(id: "quota-\(q.id)", symbol: "gauge.with.dots.needle.100percent",
                                         title: providerName(q.provider) + " · " + q.title,
                                         detail: tr("Au rythme actuel, cette limite sera épuisée avant le reset.", "At the current pace, this limit runs out before the reset."),
                                         urgent: true))
            }
        }
        for b in budgetsFollowed + providerBudgetsFollowed where !b.level.isEmpty {
            items.append(LookoutItem(id: "budget-\(b.key)", symbol: "chart.pie.fill",
                                     title: tr("Budget « \(b.name) »", "“\(b.name)” budget"),
                                     detail: tr("\(money(b.spent)) dépensés sur \(money(b.budget)) ce mois-ci.", "\(money(b.spent)) spent of \(money(b.budget)) this month."),
                                     urgent: true))
        }
        let limit = longAlert
        for s in liveSessions where LongConversation.isLong(s, limit: limit) {
            items.append(LookoutItem(id: "long-\(s.id)", symbol: "text.line.last.and.arrowtriangle.forward",
                                     title: tr("Conversation très longue · ", "Very long conversation · ") + s.project,
                                     detail: LongConversation.detail(s) + " " + LongConversation.advice))
        }
        let advice = modelAdvice(data)
        if advice.isWorthShowing {
            let onPlan = claudeOnPlan
            items.append(LookoutItem(id: "model", symbol: "arrow.down.right.circle.fill",
                                     title: tr("Passer à \(ModelAdvice.cheaperName) quand c'est possible", "Switch to \(ModelAdvice.cheaperName) when you can"),
                                     detail: onPlan ? advice.sentence(onPlan: true) : tr("Le même travail avec \(ModelAdvice.cheaperName) aurait coûté \(money(advice.cheaper)) au lieu de \(money(advice.spent)).",
                                                "The same work with \(ModelAdvice.cheaperName) would have cost \(money(advice.cheaper)) instead of \(money(advice.spent))."),
                                     saving: onPlan ? nil : advice.saved))
        }
        let cache = cacheSavings(data)
        if cache.isWorthShowing, let worst = cache.leastHelped.first {
            items.append(LookoutItem(id: "cache", symbol: "memorychip",
                                     title: tr("Cache peu utilisé · ", "Cache barely used · ") + worst.name,
                                     detail: tr("Seulement \(pct(worst.hitRate * 100)) de l'entrée relue depuis le cache. Garder les conversations ouvertes coûte moins cher.",
                                                "Only \(pct(worst.hitRate * 100)) of the input read from the cache. Keeping conversations going costs less.")))
        }
        return LookoutItem.sorted(items)
    }
}

struct LookoutCard: View {
    let items: [LookoutItem]
    var openAnalyses: () -> Void = {}

    var body: some View {
        let total = items.compactMap(\.saving).reduce(0, +)
        Section_(title: tr("À regarder", "Worth a look"), trailing: total > 0 ? tr("jusqu'à \(money(total)) d'économie", "up to \(money(total)) to save") : "") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: item.symbol).foregroundStyle(item.urgent ? EmberTokens.Colors.warning : EmberTokens.Colors.muted)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.callout.weight(.semibold))
                            Text(item.detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if let s = item.saving, s > 0 {
                            Text("−" + money(s)).font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(EmberTokens.Colors.success)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Button(tr("Voir les analyses détaillées", "See the detailed analyses"), action: openAnalyses)
                    .emberSoft()
            })
        }
    }
}
