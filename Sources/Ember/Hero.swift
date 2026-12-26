import Charts
import SwiftUI

// MARK: - Head of a page

/// One key figure under the big number.
struct HeroFact {
    let title: String, value: String, symbol: String
    /// The figure behind `value`: its digits roll up or down with it.
    var amount: Double? = nil
    var sub: String = ""
    var change: ChangeText? = nil
    /// Exact split shown in a bubble while the pointer is over the figure, behind a rounded « 1,2G ».
    var tokens: TokenSplit? = nil
}

/// Tokens of some records by kind, for the hover bubble of a « Tokens » figure.
struct TokenSplit: Equatable {
    var input = 0, output = 0, cacheRead = 0, cacheWrite = 0
    var total: Int { input + output + cacheRead + cacheWrite }

    static func of(_ rs: [UsageRecord]) -> TokenSplit {
        rs.reduce(into: TokenSplit()) {
            $0.input += $1.input; $0.output += $1.output
            $0.cacheRead += $1.cacheRead; $0.cacheWrite += $1.cacheWrite
        }
    }

    /// Kind, count and colour, in reading order.
    var parts: [(name: String, value: Int, color: Color)] {
        [(tr("Entrée", "Input"), input, .blue), (tr("Sortie", "Output"), output, .green),
         (tr("Cache lu", "Cache read"), cacheRead, .purple), (tr("Cache écrit", "Cache write"), cacheWrite, .orange)]
    }
}

/// The exact count in big, its split as one bar, then one row per kind with its share.
struct TokenSplitView: View {
    let split: TokenSplit

    private func exact(_ n: Int) -> String { n.formatted(.number.locale(Lang.locale)) }
    private func share(_ n: Int) -> String {
        guard split.total > 0 else { return "—" }
        let r = Double(n) / Double(split.total)
        if n > 0, r < 0.001 { return "< 0,1 %".replacingOccurrences(of: ",", with: Lang.locale.decimalSeparator ?? ",") }
        return r.formatted(.percent.precision(.fractionLength(r < 0.1 ? 1 : 0)).locale(Lang.locale))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Tokens · nombre exact", "Tokens · exact count").uppercased())
                    .font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Text(exact(split.total)).font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit().tracking(-0.5).lineLimit(1)
            }
            bar
            VStack(spacing: 8) {
                ForEach(split.parts, id: \.name) { p in
                    HStack(spacing: 8) {
                        Circle().fill(p.color).frame(width: 8, height: 8)
                        Text(p.name).font(.callout).foregroundStyle(.secondary)
                        Spacer(minLength: 16)
                        Text(exact(p.value)).font(.callout.weight(.semibold)).monospacedDigit()
                        Text(share(p.value)).font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
        .frame(width: 290)
    }

    /// One capsule cut in four, 2 pt apart; a kind that is used keeps at least a sliver.
    private var bar: some View {
        GeometryReader { geo in
            let used = split.parts.filter { $0.value > 0 }
            let room = max(0, geo.size.width - CGFloat(max(0, used.count - 1)) * 2)
            HStack(spacing: 2) {
                ForEach(used, id: \.name) { p in
                    Capsule().fill(p.color.gradient)
                        .frame(width: max(4, room * CGFloat(p.value) / CGFloat(max(1, split.total))))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Tracks the pointer over one figure (`@State` does not build here).
private final class HoverFlag: ObservableObject { @Published var on = false }

/// Wraps a figure: a soft highlight while the pointer is over it and, when it has a split, a bubble above it.
/// A real popover, not an overlay: the glass card clips anything drawn past its edges.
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

/// Head of a page: the spend of the period in big, how it moves, its days as a small curve, then the other key figures.
struct Hero: View {
    let caption: String
    let value: String
    var amount: Double?
    var change: ChangeText?
    var tint: Color = EmberTokens.Colors.accent
    /// Spend of each day of the period, oldest first.
    var series: [Double] = []
    var facts: [HeroFact] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(caption.uppercased()).font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                    Text(value).font(.system(size: 46, weight: .bold, design: .rounded)).tracking(-1)
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .rollingNumber(value, amount: amount)
                    if let change, !change.long.isEmpty { pill(change) }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 12)
                if series.count > 1 { spark.frame(maxWidth: 380).frame(height: 76) }
            }
            if !facts.isEmpty {
                Divider().opacity(0.6)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                        if i > 0 { Divider().frame(height: 44).padding(.horizontal, 14) }
                        FactHover(split: f.tokens) { fact(f) }
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            if let help = CardHelp.text(for: caption) { HelpButton(text: help).padding(14) }
        }
        .emberHero(tint: tint)
    }

    /// Up in red, down in green: spending more is the bad direction.
    private func pill(_ c: ChangeText) -> some View {
        let col = c.rising.map { $0 ? EmberTokens.Colors.danger : EmberTokens.Colors.success } ?? Color.secondary
        return HStack(spacing: 4) {
            if let r = c.rising { Image(systemName: r ? "arrow.up.right" : "arrow.down.right") }
            Text(c.long).lineLimit(1)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(col)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(col.opacity(0.14), in: Capsule())
        .help(c.help)
    }

    private var spark: some View {
        Chart(Array(series.enumerated()), id: \.offset) { p in
            AreaMark(x: .value("Jour", p.offset), y: .value("Dépense", p.element))
                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("Jour", p.offset), y: .value("Dépense", p.element))
                .foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .interpolationMethod(.monotone)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
        .accessibilityHidden(true)
    }

    private func fact(_ f: HeroFact) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: f.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text(f.value).font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .rollingNumber(f.value, amount: f.amount)
                if let c = f.change, !c.long.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        Text(c.long).lineLimit(1)
                        Text(c.short).lineLimit(1).accessibilityLabel(c.long)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(c.rising.map { $0 ? EmberTokens.Colors.danger : EmberTokens.Colors.success } ?? Color.secondary)
                    .help(c.help)
                } else if !f.sub.isEmpty {
                    Text(f.sub).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Title above a group of cards, outside them.
struct PageHeading: View {
    let title: String
    let symbol: String
    var tint: Color = EmberTokens.Colors.accent
    var body: some View {
        Label {
            Text(title).font(.title3.weight(.semibold)).withHelp(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .padding(.top, 6)
        .accessibilityAddTraits(.isHeader)
    }
}

extension Store {
    /// Spend of each day of the period, oldest first, days without usage at 0 so the curve shows the gaps.
    func dailyCosts(_ rs: [UsageRecord], period: Period, now: Date = Date()) -> [Double] {
        let byDay = Dictionary(grouping: rs, by: \.day).mapValues { totalCost($0) }
        let d = period.days(now: now)
        guard let first = d.from ?? byDay.keys.min(), var day = Day.date(first) else { return [] }
        let last = d.to ?? Day.string(now)
        var out: [Double] = []
        while Day.string(day) <= last, out.count < 3660 {
            out.append(byDay[Day.string(day)] ?? 0)
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }
}

extension Period {
    /// Words for the period in the head of a page.
    var heroName: String {
        if onlyDay != nil { return tr("jour choisi", "chosen day") }
        return range == .custom ? tr("dates choisies", "chosen dates") : range.title
    }
}
