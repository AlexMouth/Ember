import Charts
import SwiftUI

// MARK: - Spend chart (4 styles, chosen in Settings › Général)

enum SpendStyle: String, CaseIterable, Identifiable {
    case stacked, cumulative, heatmap, focus
    var id: String { rawValue }
    var label: String {
        switch self {
        case .stacked: "Barres et moyenne"
        case .cumulative: "Cumul du mois"
        case .heatmap: "Calendrier"
        case .focus: "Période en cours"
        }
    }
    var detail: String {
        switch self {
        case .stacked: "Barres empilées par source ou par modèle, avec la moyenne."
        case .cumulative: "Courbe cumulée du mois, projection et mois dernier."
        case .heatmap: "Un carré par jour, coloré selon la dépense."
        case .focus: "Barres fines, période en cours en avant, sans les trous."
        }
    }
    var symbol: String {
        switch self {
        case .stacked: "chart.bar.fill"
        case .cumulative: "chart.line.uptrend.xyaxis"
        case .heatmap: "square.grid.3x3.fill"
        case .focus: "chart.bar.xaxis"
        }
    }
}

final class ChartSel: ObservableObject {
    @Published var label: String?
    @Published var day: Int?
}

/// Big number with a small label above it, for chart headers.
struct ChartStat: View {
    let label: String, value: String
    var big = false
    var tint: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(big ? .system(size: 22, weight: .semibold, design: .rounded) : .system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SpendChart: View {
    @EnvironmentObject var store: Store
    let data: [UsageRecord]
    @ObservedObject var ui: DashState
    /// true: series are sources (overview). false: series are the top models (agent page).
    var stacked: Bool
    var provider: String? = nil
    var styleOverride: SpendStyle? = nil
    @AppStorage("spendStyle") private var styleRaw = SpendStyle.stacked.rawValue
    @StateObject private var hover = HoverState()
    @StateObject private var sel = ChartSel()

    struct Pt: Identifiable, Equatable {
        let date: Date, source: String, cost: Double
        var id: String { "\(date.timeIntervalSince1970)|\(source)" }
    }

    /// By date, then in legend order, so the colors of every bar stack the same way.
    static func ordered(_ pts: [Pt], by series: [String]) -> [Pt] {
        let rank = Dictionary(series.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return pts.sorted { ($0.date, rank[$0.source] ?? .max, $0.source) < ($1.date, rank[$1.source] ?? .max, $1.source) }
    }

    var style: SpendStyle { styleOverride ?? SpendStyle(rawValue: styleRaw) ?? .stacked }
    var unit: Calendar.Component { ui.mode == "Jour" ? .day : ui.mode == "Semaine" ? .weekOfYear : .month }

    // MARK: data

    /// These charts have their own period, so only the other filters apply.
    var allDays: UsageFilter { UsageFilter(provider: provider, model: ui.model, project: ui.project) }

    func points(split: Bool) -> (pts: [Pt], series: [(String, Color)]) {
        let cal = Calendar.current
        let topModels = stacked ? [] : Array(store.breakdown(data, by: \.model).prefix(3).map(\.name))
        var acc: [String: Pt] = [:]
        var seriesCost: [String: Double] = [:]
        for (k, rs) in Dictionary(grouping: data, by: { $0.day + "|" + (stacked ? $0.provider : $0.model) }) {
            let parts = k.split(separator: "|", maxSplits: 1).map(String.init)
            guard let d = Day.fmt.date(from: parts[0]) else { continue }
            let b = cal.dateInterval(of: unit, for: d)?.start ?? d
            let raw = parts.count > 1 ? parts[1] : ""
            let name = !split ? "Dépense" : stacked ? store.providerName(raw) : (topModels.contains(raw) ? raw : "Autres")
            let key = "\(b.timeIntervalSince1970)|\(name)"
            let c = store.totalCost(rs)
            acc[key] = Pt(date: b, source: name, cost: (acc[key]?.cost ?? 0) + c)
            seriesCost[name, default: 0] += c
        }
        var series: [(String, Color)]
        if !split {
            series = [("Dépense", .orange)]
        } else if stacked {
            let ids = Dictionary(grouping: data, by: \.provider).keys
            series = ids.map { (store.providerName($0), color(for: $0)) }
                .sorted { (seriesCost[$0.0] ?? 0, $1.0) > (seriesCost[$1.0] ?? 0, $0.0) }
        } else {
            let palette: [Color] = [.orange, .purple, .teal]
            series = topModels.enumerated().map { ($0.element, palette[$0.offset % palette.count]) }
            if seriesCost["Autres", default: 0] > 0 { series.append(("Autres", .gray)) }
        }
        // A point without a legend entry (an "Autres" that costs nothing) would get a color of its own.
        let names = series.map(\.0)
        return (Self.ordered(acc.values.filter { names.contains($0.source) }, by: names), series)
    }

    /// Total per bucket, in date order.
    func totals(_ pts: [Pt]) -> [(date: Date, cost: Double)] {
        Dictionary(grouping: pts, by: \.date).map { ($0.key, $0.value.reduce(0) { $0 + $1.cost }) }.sorted { $0.0 < $1.0 }
    }

    var currentBucket: Date { Calendar.current.dateInterval(of: unit, for: Date())?.start ?? Date() }
    var currentLabel: String { unit == .day ? "Aujourd'hui" : unit == .weekOfYear ? "Cette semaine" : "Ce mois-ci" }

    func stats(_ t: [(date: Date, cost: Double)]) -> (cur: Double, avg: Double) {
        let cur = t.first { $0.date == currentBucket }?.cost ?? 0
        let past = t.filter { $0.date != currentBucket && $0.cost > 0 }
        return (cur, past.isEmpty ? 0 : past.reduce(0) { $0 + $1.cost } / Double(past.count))
    }

    func deltaText(_ cur: Double, _ avg: Double) -> (String, Color) {
        guard avg > 0 else { return ("—", .secondary) }
        let d = (cur - avg) / avg * 100
        return (String(format: "%@%.0f %%", d >= 0 ? "+" : "−", abs(d)), d > 25 ? .red : d < -25 ? .green : .primary)
    }

    // MARK: body

    var body: some View {
        let trailing: String = switch style {
        case .cumulative: Date().formatted(.dateTime.month(.wide).year()).capitalizedFirst
        case .heatmap: "par jour"
        default: "USD équivalent API"
        }
        return Section_(title: "Dépense", trailing: trailing) {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                switch style {
                case .stacked: stackedView
                case .cumulative: cumulativeView
                case .heatmap: heatmapView
                case .focus: focusView
                }
            })
        }
    }

    var modePicker: some View {
        Picker("Regrouper par", selection: $ui.mode) { ForEach(["Jour", "Semaine", "Mois"], id: \.self) { Text($0) } }
            .pickerStyle(.segmented).frame(width: 240).labelsHidden()
    }

    var empty: some View {
        Text("Aucune donnée sur cette période.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
    }

    // MARK: 1. stacked bars + average

    @ViewBuilder var stackedView: some View {
        let (pts, series) = points(split: true)
        let t = totals(pts)
        let (cur, avg) = stats(t)
        let (dt, dc) = deltaText(cur, avg)
        HStack(alignment: .bottom, spacing: 24) {
            ChartStat(label: currentLabel, value: money(cur), big: true)
            ChartStat(label: "vs moyenne", value: dt, tint: dc)
            ChartStat(label: "Moyenne / " + (unit == .day ? "jour" : unit == .weekOfYear ? "semaine" : "mois"), value: money(avg))
            Spacer()
            modePicker
        }
        if pts.isEmpty { empty } else {
            Chart {
                ForEach(pts) { p in
                    BarMark(x: .value("Date", p.date, unit: unit), y: .value("USD", p.cost))
                        .foregroundStyle(by: .value("Source", p.source))
                        .accessibilityLabel(bucketText(p.date) + ", " + p.source)
                        .accessibilityValue(money(p.cost))
                }
                if avg > 0 {
                    RuleMark(y: .value("Moyenne", avg))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .accessibilityLabel("Moyenne")
                        .accessibilityValue(money(avg))
                }
                hoverRule(pts)
            }
            .chartForegroundStyleScale(domain: series.map(\.0), range: series.map(\.1))
            .chartLegend(position: .bottom, alignment: .leading)
            .chartOverlay { hoverLayer($0, hover) }
            .frame(height: 220)
        }
    }

    func bucketText(_ d: Date) -> String {
        let fmt: Date.FormatStyle = unit == .month ? .dateTime.month(.wide).year() : .dateTime.day().month(.abbreviated).year()
        return (unit == .weekOfYear ? "Semaine du " : "") + d.formatted(fmt)
    }

    @ChartContentBuilder func hoverRule(_ pts: [Pt]) -> some ChartContent {
        if let h = hover.date {
            let b = Calendar.current.dateInterval(of: unit, for: h)?.start ?? h
            let rows = pts.filter { $0.date == b }.sorted { ($0.cost, $1.source) > ($1.cost, $0.source) }
            if !rows.isEmpty {
                RuleMark(x: .value("Date", b, unit: unit)).foregroundStyle(Color.primary.opacity(0.25))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        HoverTip(lines: (rows.count > 1 ? [("Total", money(rows.reduce(0) { $0 + $1.cost }))] : [])
                                 + rows.map { ($0.source, money($0.cost)) },
                                 title: bucketText(b))
                    }
            }
        }
    }

    // MARK: 4. thin bars, current period highlighted, empty periods collapsed

    @ViewBuilder var focusView: some View {
        let t = totals(points(split: false).pts).filter { $0.cost > 0 }
        let multiYear = (t.last.map { $0.date.timeIntervalSince(t.first!.date) } ?? 0) > 330 * 86400
        let label: (Date) -> String = { d in
            switch unit {
            case .month: d.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
            default: multiYear ? d.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)) : d.formatted(.dateTime.day().month(.abbreviated))
            }
        }
        let rows = t.map { (label: label($0.date), date: $0.date, cost: $0.cost) }
        let cur = rows.first { $0.date == currentBucket }
        let best = rows.max { $0.cost < $1.cost }
        let step = max(1, Int((Double(rows.count) / 10).rounded(.up)))
        let shown = Set(rows.enumerated().filter { $0.offset % step == 0 || $0.offset == rows.count - 1 }.map(\.element.label))
        HStack(alignment: .bottom, spacing: 24) {
            ChartStat(label: currentLabel, value: money(cur?.cost ?? 0), big: true, tint: .orange)
            if let best { ChartStat(label: "Record", value: money(best.cost) + " · " + best.label) }
            ChartStat(label: "Périodes actives", value: "\(rows.count)")
            Spacer()
            modePicker
        }
        if rows.isEmpty { empty } else {
            Chart {
                ForEach(rows, id: \.label) { r in
                    let isCur = r.date == currentBucket
                    BarMark(x: .value("Période", r.label), y: .value("USD", r.cost), width: .ratio(0.45))
                        .foregroundStyle(isCur ? Color.orange : Color.orange.opacity(sel.label == r.label ? 0.75 : 0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .accessibilityLabel(bucketText(r.date))
                        .accessibilityValue(money(r.cost))
                        .annotation(position: .top, spacing: 3) {
                            if isCur || sel.label == r.label {
                                Text(money(r.cost)).font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(isCur ? Color.orange : .primary)
                            }
                        }
                }
            }
            .chartXSelection(value: $sel.label)
            .chartXAxis {
                AxisMarks(values: rows.map(\.label).filter { shown.contains($0) }) { _ in AxisValueLabel() }
            }
            .frame(height: 220)
            if unit != .day && rows.count < (t.isEmpty ? 0 : spanCount(t)) {
                Text("Les périodes sans dépense sont repliées.").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    /// Number of buckets between the first and last spending bucket, empty ones included.
    func spanCount(_ t: [(date: Date, cost: Double)]) -> Int {
        guard let a = t.first?.date, let b = t.last?.date else { return 0 }
        return (Calendar.current.dateComponents([unit], from: a, to: b).value(for: unit) ?? 0) + 1
    }

    // MARK: 2. cumulative month, projection, last month, budget

    @ViewBuilder var cumulativeView: some View {
        let m = monthSeries()
        let spent = m.cur.last?.1 ?? 0
        let all = provider == nil && !ui.isFiltered
        let f = all ? store.monthForecast : Forecast.month(spent: spent, daily: Forecast.daily(store.filtered(allDays), cost: store.cost))
        let proj = f.value
        let budget = all ? store.monthlyBudget : 0
        let prevSame = m.prev.first { $0.0 == min(m.today, m.prev.count - 1) }?.1 ?? 0
        let (dt, dc) = deltaText(spent, prevSame)
        HStack(alignment: .bottom, spacing: 24) {
            ChartStat(label: "Dépensé ce mois", value: money(spent), big: true)
            ChartStat(label: "Projection fin de mois", value: money(proj), tint: budget > 0 && proj > budget ? .red : .primary)
            if f.hasRange { ChartStat(label: "Fourchette probable", value: "\(money(f.low)) – \(money(f.high))") }
            ChartStat(label: "vs même date le mois dernier", value: dt, tint: dc)
            if budget > 0 { ChartStat(label: "Budget", value: money(budget)) }
            Spacer()
        }
        Chart {
            ForEach(m.prev, id: \.0) { p in
                LineMark(x: .value("Jour", p.0), y: .value("USD", p.1), series: .value("Série", "Mois dernier"))
                    .foregroundStyle(Color.secondary.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
            }
            ForEach(m.cur, id: \.0) { p in
                AreaMark(x: .value("Jour", p.0), y: .value("USD", p.1))
                    .foregroundStyle(LinearGradient(colors: [Color.orange.opacity(0.28), Color.orange.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Jour", p.0), y: .value("USD", p.1), series: .value("Série", "Ce mois"))
                    .foregroundStyle(Color.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if m.today < m.days && f.hasRange {
                ForEach([(m.today, spent, spent), (m.days, f.low, f.high)], id: \.0) { p in
                    AreaMark(x: .value("Jour", p.0), yStart: .value("Bas", p.1), yEnd: .value("Haut", p.2), series: .value("Série", "Fourchette"))
                        .foregroundStyle(Color.orange.opacity(0.12))
                }
            }
            if m.today < m.days {
                ForEach([(m.today, spent), (m.days, proj)], id: \.0) { p in
                    LineMark(x: .value("Jour", p.0), y: .value("USD", p.1), series: .value("Série", "Projection"))
                        .foregroundStyle(Color.orange.opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
                }
            }
            PointMark(x: .value("Jour", m.today), y: .value("USD", spent)).foregroundStyle(Color.orange).symbolSize(45)
            if budget > 0 {
                RuleMark(y: .value("Budget", budget))
                    .foregroundStyle(Color.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("budget " + money(budget)).font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let d = sel.day, d >= 0 {
                let c = m.cur.first { $0.0 == d }?.1
                let p = m.prev.first { $0.0 == d }?.1
                RuleMark(x: .value("Jour", d)).foregroundStyle(Color.primary.opacity(0.25))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        HoverTip(lines: (c.map { [("Ce mois", money($0))] } ?? []) + (p.map { [("Mois dernier", money($0))] } ?? []),
                                 title: "Jour \(d)")
                    }
            }
        }
        .chartXSelection(value: $sel.day)
        .chartXScale(domain: 0...max(m.days, m.prev.count - 1))
        .chartXAxis { AxisMarks(values: [1, 8, 15, 22, m.days]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)") } } }
        .frame(height: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dépense cumulée du mois")
        .accessibilityValue(spokenMonth(spent: spent, today: m.today, days: m.days, forecast: f,
                                        lastMonth: m.prev.last?.1, budget: budget))
        HStack(spacing: 14) {
            legend(Color.orange, "Ce mois")
            legend(Color.orange.opacity(0.8), f.hasRange ? "Projection et fourchette" : "Projection", dashed: true)
            legend(Color.secondary.opacity(0.45), "Mois dernier")
        }
    }

    /// What VoiceOver reads for the month chart, built in steps: one long expression is too slow to type-check.
    func spokenMonth(spent: Double, today: Int, days: Int, forecast f: MonthForecast, lastMonth: Double?, budget: Double) -> String {
        var s = "\(money(spent)) au jour \(today) sur \(days). Projection : \(money(f.value))"
        s += f.hasRange ? ", probablement entre \(money(f.low)) et \(money(f.high))." : "."
        if let last = lastMonth { s += " Mois dernier : \(money(last)) au total." }
        if budget > 0 { s += " Budget : \(money(budget))." }
        return s
    }

    func legend(_ c: Color, _ t: String, dashed: Bool = false) -> some View {
        HStack(spacing: 5) {
            Path { p in p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: 14, y: 1)) }
                .stroke(c, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                .frame(width: 14, height: 2)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Cumulative spend per day of month, for this month (up to today) and the previous one.
    func monthSeries() -> (cur: [(Int, Double)], prev: [(Int, Double)], days: Int, today: Int) {
        let cal = Calendar.current, now = Date()
        let prevDate = cal.date(byAdding: .month, value: -1, to: now) ?? now
        let curP = String(Day.string(now).prefix(7)), prevP = String(Day.string(prevDate).prefix(7))
        var cur: [Int: Double] = [:], prev: [Int: Double] = [:]
        let rs = store.filtered(allDays).filter { $0.day.hasPrefix(curP) || $0.day.hasPrefix(prevP) }
        for (day, g) in Dictionary(grouping: rs, by: \.day) {
            let d = Int(day.suffix(2)) ?? 0, c = store.totalCost(g)
            if day.hasPrefix(curP) { cur[d, default: 0] += c } else { prev[d, default: 0] += c }
        }
        let n = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        let pn = cal.range(of: .day, in: .month, for: prevDate)?.count ?? 30
        let today = cal.component(.day, from: now)
        func cum(_ m: [Int: Double], _ upTo: Int) -> [(Int, Double)] {
            var s = 0.0
            return [(0, 0)] + (1...max(upTo, 1)).map { s += m[$0] ?? 0; return ($0, s) }
        }
        return (cum(cur, today), prev.isEmpty ? [] : cum(prev, pn), n, today)
    }

    // MARK: 3. calendar heatmap

    @ViewBuilder var heatmapView: some View {
        let details = Dictionary(grouping: store.filtered(allDays), by: \.day).mapValues { day in
            Dictionary(grouping: day) { stacked ? store.providerName($0.provider) : $0.model }
                .map { (name: $0.key, cost: store.totalCost($0.value)) }
        }
        SpendHeatmap(details: details, selected: ui.period.onlyDay) { ui.pick($0) }
    }
}
