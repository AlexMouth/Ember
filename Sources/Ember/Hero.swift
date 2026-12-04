import Charts
import SwiftUI

// MARK: - Head of a page

/// One key figure under the big number.
struct HeroFact {
    let title: String, value: String, symbol: String
    var sub: String = ""
    var change: ChangeText? = nil
}

/// Head of a page: the spend of the period in big, how it moves, its days as a small curve, then the other key figures.
struct Hero: View {
    let caption: String
    let value: String
    var change: ChangeText?
    var tint: Color = .orange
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
                        fact(f)
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .card(radius: 20)
    }

    /// Up in red, down in green: spending more is the bad direction.
    private func pill(_ c: ChangeText) -> some View {
        let col = c.rising.map { $0 ? Color.red : Color.green } ?? Color.secondary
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
                if let c = f.change, !c.long.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        Text(c.long).lineLimit(1)
                        Text(c.short).lineLimit(1).accessibilityLabel(c.long)
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(c.rising.map { $0 ? Color.red : Color.green } ?? Color.secondary)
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
    var tint: Color = .orange
    var body: some View {
        Label {
            Text(title).font(.title3.weight(.semibold))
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
