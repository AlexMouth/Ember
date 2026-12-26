import SwiftUI

// MARK: - Summary sentence

/// One sentence at the top of the home page: the month so far, compared with last month at the same date,
/// then where the month should end against the budget.
enum HomeSummary {
    static func sentence(month: Double, lastMonth: Double?, projection: Double, budget: Double) -> String {
        var out = tr("Ce mois-ci : ", "This month: ") + money(month)
        if let lastMonth, lastMonth > 0, month > 0 {
            let change = (month - lastMonth) / lastMonth
            let times = Int((month / lastMonth).rounded())
            let points = Int((abs(change) * 100).rounded())
            let share = "\(points)" + Lang.percent
            if points < 3 {
                out += tr(", comme le mois dernier à la même date", ", about the same as last month at this date")
            } else if change < 0 {
                out += tr(", \(share) de moins que le mois dernier à la même date", ", \(share) less than last month at this date")
            } else if change >= 2 {  // "988 % more" is hard to picture
                out += tr(", \(times) fois plus que le mois dernier à la même date", ", \(times) times last month at this date")
            } else {
                out += tr(", \(share) de plus que le mois dernier à la même date", ", \(share) more than last month at this date")
            }
        }
        out += ". "
        if budget > 0 {
            out += projection <= budget
                ? tr("Au rythme actuel, tu restes dans ton budget (\(money(budget))).", "At the current pace, you stay within your budget (\(money(budget))).")
                : tr("Au rythme actuel, tu dépasserais ton budget de \(money(projection - budget)).", "At the current pace, you would go \(money(projection - budget)) over budget.")
        } else if projection > month {
            out += tr("Fin de mois prévue vers \(money(projection)).", "Month end expected around \(money(projection)).")
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Spend of the previous month from its 1st to the same day number (cut at its last day).
    static func lastMonthSoFar(_ records: [UsageRecord], now: Date = Date(), cost: (UsageRecord) -> Double) -> Double? {
        let cal = Calendar.current
        guard let start = cal.date(byAdding: .month, value: -1, to: cal.startOfMonth(now)),
              let days = cal.range(of: .day, in: .month, for: start)?.count else { return nil }
        let day = min(cal.component(.day, from: now), days)
        guard let end = cal.date(byAdding: .day, value: day - 1, to: start) else { return nil }
        let from = Day.string(start), to = Day.string(end)
        // Without usage before that month, the comparison would show a false rise.
        guard records.contains(where: { $0.day < from }) || records.contains(where: { $0.day >= from && $0.day <= to }) else { return nil }
        return records.lazy.filter { $0.day >= from && $0.day <= to }.reduce(0) { $0 + cost($1) }
    }
}

extension Calendar {
    func startOfMonth(_ d: Date) -> Date { date(from: dateComponents([.year, .month], from: d)) ?? d }
}

struct HomeSummaryLine: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.medium)).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - « À regarder »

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
                        Image(systemName: item.symbol).foregroundStyle(item.urgent ? EmberTokens.Colors.warning : Color.secondary)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.callout.weight(.semibold))
                            Text(item.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if let s = item.saving, s > 0 {
                            Text("−" + money(s)).font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(EmberTokens.Colors.success)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Button(tr("Voir les analyses détaillées", "See the detailed analyses"), action: openAnalyses)
                    .buttonStyle(.link).font(.callout)
            })
        }
    }
}

// MARK: - Order and hidden cards

/// The cards of the home page that can be moved or hidden. The hero and the summary stay on top.
enum HomeCard: String, CaseIterable, Identifiable {
    case lookout, limits, value, small, money, analyses
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lookout: tr("À regarder", "Worth a look")
        case .limits: tr("Limites des abonnements", "Subscription limits")
        case .value: tr("Rentabilité de l'abonnement", "Subscription value")
        case .small: tr("Objectif, budgets et badges", "Goal, budgets and badges")
        case .money: tr("Où part l'argent", "Where the money goes")
        case .analyses: tr("Lien vers les analyses", "Link to the analyses")
        }
    }
}

/// Order of the home cards and the ones hidden, kept in one line: "limits,-lookout,small,…" ("-" = hidden).
struct HomeLayout: Equatable {
    var order: [HomeCard]
    var hidden: Set<HomeCard>

    static let standard = HomeLayout(order: [.lookout, .limits, .value, .small, .money, .analyses], hidden: [])

    init(order: [HomeCard], hidden: Set<HomeCard>) { self.order = order; self.hidden = hidden }

    /// Unknown names are dropped; cards missing from the line come back at their usual place.
    init(_ text: String) {
        var order: [HomeCard] = [], hidden: Set<HomeCard> = []
        for part in text.split(separator: ",") {
            let off = part.hasPrefix("-")
            guard let card = HomeCard(rawValue: String(off ? part.dropFirst() : part)), !order.contains(card) else { continue }
            order.append(card)
            if off { hidden.insert(card) }
        }
        for (i, card) in Self.standard.order.enumerated() where !order.contains(card) {
            order.insert(card, at: min(i, order.count))
        }
        self.init(order: order, hidden: hidden)
    }

    var text: String { order.map { (hidden.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",") }
    var visible: [HomeCard] { order.filter { !hidden.contains($0) } }

    /// Moves a card one place up (-1) or down (+1) among the visible ones.
    mutating func move(_ card: HomeCard, by step: Int) {
        let shown = visible
        guard let i = shown.firstIndex(of: card), shown.indices.contains(i + step) else { return }
        let other = shown[i + step]
        guard let a = order.firstIndex(of: card), let b = order.firstIndex(of: other) else { return }
        order.swapAt(a, b)
    }

    func canMove(_ card: HomeCard, by step: Int) -> Bool {
        guard let i = visible.firstIndex(of: card) else { return false }
        return visible.indices.contains(i + step)
    }
}

extension View {
    /// Right-click on a home card: move it up or down, or hide it.
    func homeCardMenu(_ card: HomeCard, _ layout: Binding<String>) -> some View {
        contextMenu {
            let current = HomeLayout(layout.wrappedValue)
            Button(tr("Monter", "Move up"), systemImage: "arrow.up") {
                var l = current; l.move(card, by: -1); layout.wrappedValue = l.text
            }.disabled(!current.canMove(card, by: -1))
            Button(tr("Descendre", "Move down"), systemImage: "arrow.down") {
                var l = current; l.move(card, by: 1); layout.wrappedValue = l.text
            }.disabled(!current.canMove(card, by: 1))
            Divider()
            Button(tr("Masquer cette carte", "Hide this card"), systemImage: "eye.slash") {
                var l = current; l.hidden.insert(card); layout.wrappedValue = l.text
            }
        }
    }
}

/// At the bottom of the home page, while cards are hidden: one click shows them again.
struct HiddenCardsBar: View {
    let hidden: [HomeCard]
    let showAll: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash").foregroundStyle(.secondary)
            Text(hidden.count == 1 ? tr("1 carte masquée : ", "1 hidden card: ") : tr("\(hidden.count) cartes masquées : ", "\(hidden.count) hidden cards: "))
                .foregroundStyle(.secondary)
                + Text(hidden.map(\.title).joined(separator: ", ")).foregroundStyle(.secondary)
            Spacer()
            Button(tr("Tout réafficher", "Show all"), action: showAll).buttonStyle(.link)
        }
        .font(.callout)
    }
}

/// Link from the home page to the analyses.
struct AnalysesLinkCard: View {
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "chart.xyaxis.line").font(.title3).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Analyses", "Analyses")).font(.headline)
                    Text(tr("Heures chères, coût par message, cache, semaines par projet, historique des prix",
                            "Costly hours, cost per message, cache, project weeks, price history"))
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .emberCard()
    }
}

// MARK: - Analyses page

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
            if showGroups { ProjectGroupsCard(totals: groups) }
            if hourGrid.isWorthShowing { HourHeatmapCard(grid: hourGrid) }
            if advice.isWorthShowing { ModelAdviceCard(advice: advice) }
            if !perMessage.isEmpty { MessageCostCard(rows: perMessage) }
            if !tools.isEmpty { ToolCostCard(rows: tools) }
            if cache.isWorthShowing { CacheSavingsCard(savings: cache) }
            if !weeks.isEmpty { ProjectWeeksCard(rows: weeks) }
            if !priceChanges.isEmpty { PriceHistoryCard(changes: priceChanges) }
            let nothing = !showGroups && !hourGrid.isWorthShowing && !advice.isWorthShowing && perMessage.isEmpty && tools.isEmpty
                && !cache.isWorthShowing && weeks.isEmpty && priceChanges.isEmpty
            if nothing {
                Text(tr("Pas encore assez d'usage pour une analyse sur cette période.", "Not enough usage yet for an analysis over this period."))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
            }
        }
    }
}
