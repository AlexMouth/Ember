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
                        selection: $ui.project, tint: .blue)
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
    var tint: Color = .orange
    var limit = 5
    @StateObject private var ex = ExpandState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rows = store.breakdown(data, by: key, name: name)
        let total = max(rows.reduce(0) { $0 + $1.cost }, 0.0001)
        let lead = max(rows.first?.cost ?? 0, 0.0001)
        // The picked row stays in sight, with its real rank.
        let shown = rows.enumerated().filter { ex.open || $0.offset < limit || $0.element.key == selection.wrappedValue }
            .map { (rank: $0.offset + 1, row: $0.element) }
        return Section_(title: title, trailing: rows.isEmpty ? "" : "\(rows.count)") {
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
                    Text(r.name.isEmpty ? "—" : r.name).lineLimit(1).truncationMode(.middle)
                    if key == \UsageRecord.model && Pricing.shared.isApproximate(r.name) {
                        Text("≈").foregroundStyle(.orange).help(tr("Prix approché par famille", "Price approximated by family"))
                    }
                    Spacer(minLength: 8)
                    Text(compact(r.tokens)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                    Text(money(r.cost)).font(.callout.weight(.semibold).monospacedDigit())
                }
                HStack(spacing: 8) {
                    shareBar(r.cost / lead, tint.opacity(rank == 1 ? 1 : 0.6))
                    Text(shareText(r.cost / total)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 42, alignment: .trailing)
                }
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(picked ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Token types on a log scale, so the huge cache-read share doesn't flatten everything else.
struct TokenBreakdown: View {
    let data: [UsageRecord]
    var body: some View {
        let parts: [(String, Int, Color)] = [
            (tr("Entrée", "Input"), data.reduce(0) { $0 + $1.input }, .blue), (tr("Sortie", "Output"), data.reduce(0) { $0 + $1.output }, .orange),
            (tr("Cache écrit", "Cache write"), data.reduce(0) { $0 + $1.cacheWrite }, .purple), (tr("Cache lu", "Cache read"), data.reduce(0) { $0 + $1.cacheRead }, .teal),
        ].sorted { $0.1 > $1.1 }
        let total = parts.reduce(0) { $0 + $1.1 }
        let top = log10(Double(max(parts.first?.1 ?? 1, 1)) + 1)
        return Section_(title: tr("Répartition des tokens", "Token breakdown"), trailing: compact(total)) {
            AnyView(VStack(alignment: .leading, spacing: 10) {
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Circle().fill(p.2).frame(width: 7, height: 7)
                            Text(p.0).lineLimit(1)
                        }
                        .frame(width: 110, alignment: .leading)
                        shareBar(top > 0 ? log10(Double(p.1) + 1) / top : 0, p.2)
                        Text(compact(p.1)).font(.callout.weight(.semibold).monospacedDigit()).frame(width: 64, alignment: .trailing)
                        Text(shareText(Double(p.1) / Double(max(total, 1)))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("Barres en échelle logarithmique : sans elle, le cache lu écraserait tout le reste.", "Bars on a log scale: without it, cache reads would dwarf everything else."))
                    .font(.caption).foregroundStyle(.tertiary)
            })
        }
    }
}
