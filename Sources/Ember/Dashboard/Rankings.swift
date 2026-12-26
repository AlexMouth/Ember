import Charts
import SwiftUI

// MARK: - Rankings (models, projects) and token mix

final class ExpandState: ObservableObject { @Published var open = false }

func shareText(_ f: Double) -> String {
    f <= 0 ? ("0" + Lang.percent) : f < 0.001 ? tr("<0,1 %", "<0.1%") : f < 0.1 ? decimal(f * 100) + Lang.percent : pct(f * 100)
}

/// Models and projects side by side. Each list ignores its own filter, so another row can be picked.
struct Rankings: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState
    let provider: String?
    let models: String
    let projects: String
    let tint: Color

    var body: some View {
        let f = ui.filter(provider: provider)
        var anyModel = f, anyProject = f
        anyModel.model = nil
        anyProject.project = nil
        return HStack(alignment: .top, spacing: gridSpacing) {
            RankingCard(title: models, data: store.filtered(anyModel), key: \.model, selection: $ui.model, tint: tint)
            RankingCard(title: projects, data: store.filtered(anyProject), key: \.projectKey, name: \.project,
                        selection: $ui.project, tint: .blue,
                        times: ui.model == nil ? ProjectTime.byProject(store.sessions, anyProject) : [:])
        }
    }
}

/// Ranked list by cost: rank, name, bar proportional to the leader, share of the total. Top 5, then expandable.
struct RankingCard: View {
    @EnvironmentObject var store: Store
    let title: String
    let data: [UsageRecord]
    let key: KeyPath<UsageRecord, String>
    var name: KeyPath<UsageRecord, String>? = nil
    /// Key of the row the page is filtered on.
    let selection: Binding<String?>
    var tint: Color = EmberTokens.Colors.accent
    var limit = 5
    /// Active time by key, shown when there is some (projects only).
    var times: [String: TimeInterval] = [:]
    @StateObject private var ex = ExpandState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = store.breakdown(data, by: key, name: name)
        let total = max(rows.reduce(0) { $0 + $1.cost }, 0.0001)
        let lead = max(rows.first?.cost ?? 0, 0.0001)
        // The picked row stays in sight, with its real rank.
        let shown = rows.enumerated().filter { ex.open || $0.offset < limit || $0.element.key == selection.wrappedValue }
            .map { (rank: $0.offset + 1, row: $0.element) }
        return Section_(title: title, trailing: rows.isEmpty ? "" : "\(rows.count)", fold: name == nil ? "models" : "projects") {
            AnyView(VStack(alignment: .leading, spacing: 3) {
                if rows.isEmpty { Text(tr("Aucune donnée.", "No data.")).foregroundStyle(.secondary) }
                ForEach(shown, id: \.row.key) { item in
                    let picked = item.row.key == selection.wrappedValue
                    Button { selection.wrappedValue = picked ? nil : item.row.key } label: {
                        line(item.rank, item.row, lead: lead, total: total, picked: picked)
                    }
                    .buttonStyle(.plain)
                    .help(picked ? tr("Retirer ce filtre", "Remove this filter") : tr("N'afficher que cette ligne", "Show only this row"))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityHint(picked ? tr("Retire le filtre", "Removes the filter") : tr("Filtre la page", "Filters the page"))
                }
                if rows.count > shown.count || (ex.open && rows.count > limit) {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { ex.open.toggle() } } label: {
                        Label(ex.open ? tr("Afficher moins", "Show less") : tr("Afficher \(rows.count - shown.count) de plus", "Show \(rows.count - shown.count) more"),
                              systemImage: ex.open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .padding(.leading, 28).padding(.top, 4)
                }
            })
        }
    }

    func line(_ rank: Int, _ r: Breakdown, lead: Double, total: Double, picked: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(rank)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(rank == 1 ? tint : Color.secondary)
                .frame(width: 18, alignment: .trailing)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(r.name.isEmpty ? "—" : key == \UsageRecord.model ? modelName(r.name) : r.name).lineLimit(1).truncationMode(.middle)
                    if key == \UsageRecord.model && Pricing.shared.isApproximate(r.name) {
                        Text("≈").foregroundStyle(EmberTokens.Colors.warning).help(tr("Prix approché par famille", "Price approximated by family"))
                    }
                    Spacer(minLength: 8)
                    Text(compact(r.tokens)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                    Text(money(r.cost)).font(.callout.weight(.semibold).monospacedDigit())
                }
                HStack(spacing: 8) {
                    shareBar(r.cost / lead, tint.opacity(rank == 1 ? 1 : 0.6))
                    Text(shareText(r.cost / total)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                    if !times.isEmpty {
                        let time = times[r.key].map { $0 >= 60 ? durationText($0) : "<1 min" }
                        Text(time ?? "—").font(.caption2.monospacedDigit()).foregroundStyle(time == nil ? .tertiary : .secondary)
                            .frame(width: 68, alignment: .trailing)
                            .help(tr("Temps actif avec l'IA", "Active time with the AI"))
                            .accessibilityLabel(time.map { tr("temps actif \($0)", "active time \($0)") } ?? tr("temps inconnu", "unknown time"))
                    }
                }
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(picked ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Token types, each bar as long as its share of the total.
struct TokenBreakdown: View {
    let data: [UsageRecord]
    var body: some View {
        let parts: [(String, Int, Color)] = [
            (tr("Entrée", "Input"), data.reduce(0) { $0 + $1.input }, .blue), (tr("Sortie", "Output"), data.reduce(0) { $0 + $1.output }, .orange),
            (tr("Cache écrit", "Cache write"), data.reduce(0) { $0 + $1.cacheWrite }, .purple), (tr("Cache lu", "Cache read"), data.reduce(0) { $0 + $1.cacheRead }, .teal),
        ].sorted { $0.1 > $1.1 }
        let total = parts.reduce(0) { $0 + $1.1 }
        return Section_(title: tr("Répartition des tokens", "Token breakdown"), trailing: compact(total)) {
            AnyView(VStack(alignment: .leading, spacing: 10) {
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(p.2).frame(width: 7, height: 7)
                            Text(p.0).lineLimit(1)
                        }
                        .frame(width: 110, alignment: .leading)
                        shareBar(Double(p.1) / Double(max(total, 1)), p.2)
                        Text(compact(p.1)).font(.callout.weight(.semibold).monospacedDigit()).frame(width: 64, alignment: .trailing)
                        Text(shareText(Double(p.1) / Double(max(total, 1)))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let first = parts.first, first.0 == tr("Cache lu", "Cache read"), first.1 * 2 > total {
                    Text(tr("Il est normal que le cache lu domine : l'IA relit toute la conversation à chaque message, à prix réduit.", "It is normal for cache reads to dominate: the AI rereads the whole conversation at each message, at a reduced price."))
                        .font(.caption).foregroundStyle(.tertiary)
                }
            })
        }
    }
}
