import SwiftUI

/// One figure beside the spend of the period.
struct SpendFact {
    let title: String, value: String
    var amount: Double? = nil
    var help: String = ""
    /// Exact split shown in a bubble while the pointer is over the figure, behind a rounded « 1,2G ».
    var tokens: TokenSplit? = nil
}

/// The spend of the period in big, how it moves, and the figures that go with it.
struct SpendFacts {
    var cost: Double
    var change: ChangeText?
    var facts: [SpendFact]

    @MainActor static func of(_ data: [UsageRecord], store: Store, ui: DashState, provider: String?) -> SpendFacts {
        let cost = store.totalCost(data), tokens = store.totalTokens(data)
        let changes = store.changes(ui.period, provider: provider, model: ui.model, project: ui.project)
        var facts = [SpendFact(title: "Tokens", value: compact(tokens), amount: Double(tokens), help: changes?.tokens.long ?? "", tokens: TokenSplit.of(data))]
        if provider == nil {
            facts.append(SpendFact(title: tr("Rythme", "Pace"), value: money(store.burnRate) + "/h", amount: store.burnRate, help: tr("3 dernières heures", "last 3 hours")))
        } else {
            facts.append(SpendFact(title: "Tokens / " + Currency.current.symbol, value: cost > 0 ? compact(Int(Double(tokens) / Currency.current.shown(cost))) : "—"))
        }
        return SpendFacts(cost: cost, change: changes?.cost, facts: facts)
    }
}

/// Tracks the pointer over one figure (`@State` does not build here).
private final class HoverFlag: ObservableObject { @Published var on = false }

/// Wraps a figure: a soft highlight while the pointer is over it and, when it has a split, a bubble above it.
/// A real popover, not an overlay: it must be able to leave the card.
private struct FactHover<Content: View>: View {
    let split: TokenSplit?
    @ViewBuilder let content: Content
    @StateObject private var hover = HoverFlag()
    @StateObject private var shown = HoverFlag()
    var body: some View {
        content
            .padding(6)
            .background(Color.primary.opacity(hover.on && split != nil ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(-6)
            .contentShape(Rectangle())
            .onHover { inside in
                guard split != nil else { return }
                hover.on = inside
                if inside {
                    // A short wait, so a pointer only passing by does not open it.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if hover.on { shown.on = true } }
                } else {
                    shown.on = false
                }
            }
            .animation(.easeOut(duration: 0.15), value: hover.on)
            .popover(isPresented: $shown.on, arrowEdge: .top) {
                if let split { TokenSplitView(split: split) }
            }
    }
}

struct SpendHeader: View {
    let spend: SpendFacts

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 22) { figure; Spacer(minLength: 0); facts }
            VStack(alignment: .leading, spacing: 10) { figure; HStack(spacing: 22) { facts } }
        }
    }

    private var figure: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(money(spend.cost)).font(.ember(38)).tracking(-0.5).monospacedDigit().lineLimit(1).fixedSize()
                .rollingNumber(money(spend.cost), amount: spend.cost)
            if let c = spend.change, !c.short.isEmpty {
                // Up in red, down in green: spending more is the bad direction.
                Text(c.short).font(.callout).lineLimit(1).fixedSize()
                    .foregroundStyle(c.rising.map { $0 ? EmberTokens.Colors.danger : EmberTokens.Colors.success } ?? EmberTokens.Colors.muted)
                    .help(c.long + "\n" + c.help).accessibilityLabel(c.long)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var facts: some View {
        ForEach(spend.facts, id: \.title) { f in
            FactHover(split: f.tokens) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.title).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    Text(f.value).font(.ember(17)).monospacedDigit().rollingNumber(f.value, amount: f.amount)
                }
                .lineLimit(1).fixedSize()
                .help(f.help)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
