import SwiftUI

// MARK: - Rankings (models, projects) and token mix

final class ExpandState: ObservableObject { @Published var open = false }

func shareText(_ f: Double) -> String {
    f <= 0 ? ("0" + Lang.percent) : f < 0.001 ? tr("<0,1 %", "<0.1%") : f < 0.1 ? decimal(f * 100) + Lang.percent : pct(f * 100)
}

/// The models and the projects of a page. Each list ignores its own filter, so another row can be picked.
@MainActor enum Rankings {
    static func models(_ store: Store, _ ui: DashState, provider: String?, title: String) -> RankingCard {
        var f = ui.filter(provider: provider)
        f.model = nil
        return RankingCard(title: title, data: store.filtered(f), key: \.model, selection: Binding { ui.model } set: { ui.model = $0 })
    }

    static func projects(_ store: Store, _ ui: DashState, provider: String?, title: String) -> RankingCard {
        var f = ui.filter(provider: provider)
        f.project = nil
        return RankingCard(title: title, data: store.filtered(f), key: \.projectKey, name: \.project,
                           selection: Binding { ui.project } set: { ui.project = $0 },
                           times: ui.model == nil ? ProjectTime.byProject(store.sessions, f) : [:])
    }
}

/// Ranked list by cost: name, amount, and a bar as long as its share of the leader, cut by AI. Top 5, then expandable.
struct RankingCard: View {
    @EnvironmentObject var store: Store
    let title: String
    let data: [UsageRecord]
    let key: KeyPath<UsageRecord, String>
    var name: KeyPath<UsageRecord, String>? = nil
    /// Key of the row the page is filtered on.
    let selection: Binding<String?>
    var limit = 5
    /// Active time by key, shown when there is some (projects only).
    var times: [String: TimeInterval] = [:]
    @StateObject private var ex = ExpandState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What each AI cost in each row, the dearest AI of the page first so that the colours line up.
    private var parts: [String: [(color: Color, value: Double)]] {
        var byRow: [String: [String: Double]] = [:], total: [String: Double] = [:]
        for r in data {
            let c = store.cost(r)
            byRow[r[keyPath: key], default: [:]][r.provider, default: 0] += c
            total[r.provider, default: 0] += c
        }
        let order = total.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        return byRow.mapValues { row in order.compactMap { id in row[id].map { (color(for: id), $0) } } }
    }

    var body: some View {
        let rows = store.breakdown(data, by: key, name: name)
        let total = max(rows.reduce(0) { $0 + $1.cost }, 0.0001)
        let lead = max(rows.first?.cost ?? 0, 0.0001)
        let parts = parts
        // The picked row stays in sight.
        let shown = rows.enumerated().filter { ex.open || $0.offset < limit || $0.element.key == selection.wrappedValue }.map(\.element)
        return Section_(title: title, trailing: rows.isEmpty ? "" : "\(rows.count)", fold: name == nil ? "models" : "projects") {
            AnyView(VStack(alignment: .leading, spacing: 4) {
                if rows.isEmpty { Text(tr("Aucune donnée.", "No data.")).foregroundStyle(EmberTokens.Colors.muted) }
                ForEach(shown, id: \.key) { row in
                    let picked = row.key == selection.wrappedValue
                    Button { selection.wrappedValue = picked ? nil : row.key } label: {
                        line(row, parts[row.key] ?? [], lead: lead, picked: picked)
                    }
                    .buttonStyle(.plain)
                    .help(shareText(row.cost / total) + " · " + compact(row.tokens) + " tokens\n"
                          + (picked ? tr("Retirer ce filtre", "Remove this filter") : tr("N'afficher que cette ligne", "Show only this row")))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityHint(picked ? tr("Retire le filtre", "Removes the filter") : tr("Filtre la page", "Filters the page"))
                }
                if rows.count > shown.count || (ex.open && rows.count > limit) {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { ex.open.toggle() } } label: {
                        Text(ex.open ? tr("Afficher moins", "Show less") : tr("Afficher \(rows.count - shown.count) de plus", "Show \(rows.count - shown.count) more"))
                    }
                    .emberSoft().controlSize(.small).padding(.top, 6).padding(.leading, 8)
                }
            }
            .padding(.horizontal, -8))
        }
    }

    func line(_ r: Breakdown, _ parts: [(color: Color, value: Double)], lead: Double, picked: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(r.name.isEmpty ? "—" : key == \UsageRecord.model ? modelName(r.name) : r.name).lineLimit(1).truncationMode(.middle)
                if key == \UsageRecord.model && Pricing.shared.isApproximate(r.name) {
                    Text("≈").foregroundStyle(EmberTokens.Colors.warning).help(tr("Prix approché par famille", "Price approximated by family"))
                }
                Spacer(minLength: 8)
                if let t = times[r.key] {
                    let text = t >= 60 ? durationText(t) : "<1 min"
                    Text(text).font(.caption.monospacedDigit()).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).fixedSize()
                        .help(tr("Temps actif avec l'IA", "Active time with the AI"))
                        .accessibilityLabel(tr("temps actif \(text)", "active time \(text)"))
                }
                Text(money(r.cost)).monospacedDigit().lineLimit(1).fixedSize()
            }
            .font(.callout.weight(.medium))
            StackedBar(parts: parts, whole: lead)
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(picked ? Palette.inner.color : .clear, in: RoundedRectangle(cornerRadius: EmberTokens.controlRadius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Token types, each bar as long as its share of the total.
struct TokenBreakdown: View {
    let data: [UsageRecord]
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        let split = TokenSplit.of(data)
        let parts = split.parts.sorted { $0.value > $1.value }
        Section_(title: tr("Répartition des tokens", "Token breakdown"), trailing: compact(split.total)) {
            AnyView(VStack(alignment: .leading, spacing: 16) {
                ForEach(parts, id: \.name) { p in
                    let share = Double(p.value) / Double(max(split.total, 1))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(p.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(shareText(share)).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                            Text(compact(p.value))
                        }
                        .font(.callout.weight(.medium)).monospacedDigit()
                        shareBar(share, tint)
                    }
                    .accessibilityElement(children: .combine)
                }
                if split.cacheRead * 2 > split.total {
                    Text(tr("Il est normal que le cache lu domine : l'IA relit toute la conversation à chaque message, à prix réduit.", "It is normal for cache reads to dominate: the AI rereads the whole conversation at each message, at a reduced price."))
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                }
            })
        }
    }
}
