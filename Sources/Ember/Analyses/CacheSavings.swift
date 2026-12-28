import SwiftUI

/// What the prompt cache saved: tokens read back from the cache cost far less than fresh input,
/// minus the extra paid to write them there.
struct CacheSavings: Equatable {
    struct Row: Equatable, Identifiable {
        var key: String
        var name: String
        var saved: Double = 0
        var cacheRead: Int = 0
        /// Every input token: fresh, read from the cache and written to it.
        var input: Int = 0
        var id: String { key }
        /// Share of the input read from the cache.
        var hitRate: Double { input > 0 ? Double(cacheRead) / Double(input) : 0 }
    }

    /// Net saving over the period, in dollars.
    var saved: Double = 0
    /// What the same work would have cost with no cache at all.
    var withoutCache: Double = 0
    var cacheRead: Int = 0
    var input: Int = 0
    /// Projects, the ones that save the most first.
    var projects: [Row] = []

    var hitRate: Double { input > 0 ? Double(cacheRead) / Double(input) : 0 }
    var isWorthShowing: Bool { input > 0 && cacheRead > 0 }
    /// Projects with a real amount of input but little read from the cache, the least helped first.
    var leastHelped: [Row] {
        let floor = Double(input) * 0.02
        return projects.filter { Double($0.input) >= floor && $0.hitRate < 0.5 }
            .sorted { $0.hitRate < $1.hitRate }.prefix(3).map { $0 }
    }

    /// Dollars saved by one record; negative when writing to the cache cost more than it gave back.
    nonisolated static func saved(_ r: UsageRecord, _ p: Price) -> Double {
        let write5m = max(r.cacheWrite - r.cacheWrite1h, 0)
        let gain = Double(r.cacheRead) * (p.input - p.cacheRead)
        let extra = Double(write5m) * (p.cacheWrite - p.input) + Double(r.cacheWrite1h) * (p.cacheWrite1h - p.input)
        return (gain - extra) / 1_000_000
    }

    nonisolated static func make(_ rs: [UsageRecord], price: (UsageRecord) -> Price?, cost: (UsageRecord) -> Double,
                                 name: (String) -> String) -> CacheSavings {
        var out = CacheSavings()
        var rows: [String: Row] = [:]
        for r in rs where !r.estimated {
            guard let p = price(r) else { continue }
            let s = saved(r, p)
            let input = r.input + r.cacheRead + r.cacheWrite
            out.saved += s
            out.withoutCache += cost(r) + s
            out.cacheRead += r.cacheRead
            out.input += input
            let key = r.projectKey.isEmpty ? r.project : r.projectKey
            guard !key.isEmpty else { continue }
            rows[key, default: Row(key: key, name: name(key))].saved += s
            rows[key]!.cacheRead += r.cacheRead
            rows[key]!.input += input
        }
        out.projects = rows.values.sorted { ($0.saved, $1.name) > ($1.saved, $0.name) }
        return out
    }
}

extension Store {
    func cacheSavings(_ rs: [UsageRecord]) -> CacheSavings {
        CacheSavings.make(rs, price: { r in Pricing.shared.lookup(r.model)?.price(on: r.day) },
                          cost: cost, name: projectName)
    }
}

/// How much the cache saved, how much of the input it served, and which projects it helps least.
struct CacheSavingsCard: View {
    let savings: CacheSavings
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        Section_(title: tr("Économies du cache", "Cache savings"),
                 trailing: tr("période choisie", "selected period"), fold: "cache") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    fact(money(savings.saved), tr("économisés", "saved"))
                    fact(pct(savings.hitRate * 100), tr("de l'entrée lue depuis le cache", "of input read from cache"))
                    if savings.withoutCache > 0 {
                        fact(pct(savings.saved / savings.withoutCache * 100), tr("de moins que sans cache", "less than without cache"))
                    }
                }
                let top = savings.projects.prefix(4)
                if !top.isEmpty {
                    Text(tr("Ce qu'il économise par projet", "What it saves per project")).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    ForEach(Array(top)) { row in line(row, max: top.first?.saved ?? 0) }
                }
                let least = savings.leastHelped
                if !least.isEmpty {
                    Hairline()
                    Label(tr("Projets qui en profitent le moins", "Projects that benefit least"), systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    ForEach(least) { row in
                        HStack {
                            Text(row.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(tr("\(pct(row.hitRate * 100)) lu depuis le cache", "\(pct(row.hitRate * 100)) read from cache"))
                                .monospacedDigit().foregroundStyle(EmberTokens.Colors.muted)
                        }.font(.callout)
                    }
                    Text(tr("Des conversations courtes ou souvent recommencées réutilisent peu le cache.", "Short or often restarted conversations reuse the cache little."))
                        .font(.caption2).foregroundStyle(EmberTokens.Colors.faint)
                }
            })
        }
    }

    func fact(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ember(24)).monospacedDigit()
            Text(caption).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
        }
        .accessibilityElement(children: .combine)
    }

    func line(_ row: CacheSavings.Row, max top: Double) -> some View {
        HStack(spacing: 12) {
            Text(row.name).lineLimit(1).truncationMode(.middle).frame(minWidth: 80, maxWidth: 200, alignment: .leading)
            shareBar(top > 0 ? row.saved / top : 0, tint)
            Text(money(row.saved)).monospacedDigit().frame(width: 80, alignment: .trailing)
            Text(pct(row.hitRate * 100)).monospacedDigit().foregroundStyle(EmberTokens.Colors.muted).frame(width: 44, alignment: .trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(tr("\(money(row.saved)) économisés", "\(money(row.saved)) saved"))
    }
}
