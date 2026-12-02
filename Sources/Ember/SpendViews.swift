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
        .accessibilityValue("\(money(spent)) au jour \(m.today) sur \(m.days). Projection : \(money(proj))"
                            + (f.hasRange ? ", probablement entre \(money(f.low)) et \(money(f.high))." : ".")
                            + (m.prev.last.map { " Mois dernier : \(money($0.1)) au total." } ?? "")
                            + (budget > 0 ? " Budget : \(money(budget))." : ""))
        HStack(spacing: 14) {
            legend(Color.orange, "Ce mois")
            legend(Color.orange.opacity(0.8), f.hasRange ? "Projection et fourchette" : "Projection", dashed: true)
            legend(Color.secondary.opacity(0.45), "Mois dernier")
        }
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

struct SpendHeatmap: View {
    /// Cost of each agent or model, by day.
    let details: [String: [(name: String, cost: Double)]]
    /// Day shown alone in the page, and what a click on a square does.
    var selected: String?
    var pick: (Date) -> Void = { _ in }
    static let cell: CGFloat = 13, gap: CGFloat = 3, monthHeight: CGFloat = 15
    var cell: CGFloat { Self.cell }
    var gap: CGFloat { Self.gap }

    /// The day under the pointer. The gap after a square belongs to it, so the details don't flicker between two squares.
    static func index(at p: CGPoint, cols: Int, count: Int) -> Int? {
        let step = cell + gap, y = p.y - monthHeight - gap
        guard p.x >= 0, y >= 0 else { return nil }
        let c = Int(p.x / step), r = Int(y / step)
        guard c < cols, r < 7, c * 7 + r < count else { return nil }
        return c * 7 + r
    }

    /// The day reached from day `i`: by one for a day, by seven for a week. Stays put past either end.
    static func move(_ i: Int, by step: Int, count: Int) -> Int {
        (0..<count).contains(i + step) ? i + step : i
    }

    static func dayName(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalizedFirst
    }

    /// What VoiceOver reads for a day: the same content as the details shown beside its square.
    static func spoken(_ date: Date, rows: [(name: String, cost: Double)], alone: Bool) -> String {
        var parts = [dayName(date)] + tipLines(rows).map { "\($0.0) : \(money($0.1))" }
        if alone { parts.append("Seul jour affiché") }
        return parts.joined(separator: ". ")
    }

    /// The total, then the most expensive lines. The others are added up.
    static func tipLines(_ rows: [(name: String, cost: Double)], limit: Int = 4) -> [(String, Double)] {
        let sorted = rows.sorted { ($0.cost, $1.name) > ($1.cost, $0.name) }
        guard sorted.count > 1 else { return sorted.isEmpty ? [("Dépense", 0)] : sorted.map { ($0.name, $0.cost) } }
        let shown = sorted.count <= limit + 1 ? sorted.count : limit
        var lines = [("Total", sorted.reduce(0) { $0 + $1.cost })] + sorted.prefix(shown).map { ($0.name, $0.cost) }
        if shown < sorted.count { lines.append(("Autres", sorted.dropFirst(shown).reduce(0) { $0 + $1.cost })) }
        return lines
    }

    static func level(_ c: Double, max m: Double) -> Int {
        guard c > 0, m > 0 else { return 0 }
        return 1 + min(3, Int((c / m).squareRoot() * 4))
    }
    static func fill(_ l: Int) -> Color {
        l == 0 ? Color.primary.opacity(0.12) : ramp[l - 1]
    }
    /// The more expensive the day, the further from the background: darker in light mode, lighter in dark mode.
    /// Each step has at least 1.4 times the contrast of the one before, empty squares included.
    private static let ramp: [Color] = [(0xF5A04A, 0x8A4A0C), (0xD9730D, 0xBF690F), (0xAB4F06, 0xF09A2E), (0x6F2E03, 0xFFD08A)]
        .map { (light: Int, dark: Int) -> Color in
            Color(nsColor: NSColor(name: nil) { look in
                let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                let red = CGFloat((hex >> 16) & 0xFF), green = CGFloat((hex >> 8) & 0xFF), blue = CGFloat(hex & 0xFF)
                return NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
            })
        }

    var body: some View {
        GeometryReader { g in
            let cols = max(8, min(53, Int((g.size.width - 24) / (cell + gap))))
            grid(cols: cols)
        }
        .frame(height: 7 * (cell + gap) + Self.monthHeight + 4 + 72)
    }

    func grid(cols: Int) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let wd = (cal.component(.weekday, from: today) + 5) % 7               // 0 = Monday
        let start = cal.date(byAdding: .day, value: -(wd + 7 * (cols - 1)), to: today)!
        let days: [(date: Date, key: String)] = (0..<(cols * 7)).compactMap { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            return d > today ? nil : (d, Day.string(d))
        }
        let costs = days.map { (details[$0.key] ?? []).reduce(0) { $0 + $1.cost } }
        let mx = costs.max() ?? 0
        let total = costs.reduce(0, +), active = costs.filter { $0 > 0 }.count
        let rec = zip(days, costs).max { $0.1 < $1.1 }
        let fmt = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 24) {
                ChartStat(label: "\(cols) dernières semaines", value: money(total), big: true)
                ChartStat(label: "Jours actifs", value: "\(active)")
                if let rec, rec.1 > 0 { ChartStat(label: "Jour record", value: money(rec.1) + " · " + rec.0.date.formatted(fmt)) }
                Spacer()
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: gap) {
                    Text(" ").font(.system(size: 11)).frame(height: Self.monthHeight)
                    ForEach(0..<7, id: \.self) { r in
                        Text(r == 0 ? "L" : r == 2 ? "M" : r == 4 ? "V" : "").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16, height: cell)
                    }
                }
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<cols, id: \.self) { c in
                        let first = cal.date(byAdding: .day, value: c * 7, to: start)!
                        let prevFirst = cal.date(byAdding: .day, value: (c - 1) * 7, to: start)!
                        // First column only gets a label if its month lasts long enough not to collide with the next one.
                        let newMonth = c == 0 ? cal.component(.day, from: first) <= 14
                            : cal.component(.month, from: first) != cal.component(.month, from: prevFirst)
                        VStack(spacing: gap) {
                            Text(newMonth && c < cols - 2 ? first.formatted(.dateTime.month(.abbreviated)) : "")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize().frame(width: cell, height: Self.monthHeight, alignment: .leading)
                            ForEach(0..<7, id: \.self) { r in
                                let i = c * 7 + r
                                if i < days.count {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Self.fill(Self.level(costs[i], max: mx)))
                                        .frame(width: cell, height: cell)
                                } else {
                                    Color.clear.frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
                .accessibilityHidden(true)  // `HeatmapHover` speaks for the squares: up to 371 elements would be too many
                .overlay { HeatmapHover(days: days, details: details, cols: cols, selected: selected, pick: pick) }
            }
            .zIndex(1)                                                        // the details go over the legend
            HStack(spacing: 4) {
                Text("moins").font(.caption).foregroundStyle(.secondary)
                ForEach(0..<5, id: \.self) { l in RoundedRectangle(cornerRadius: 2).fill(Self.fill(l)).frame(width: 10, height: 10) }
                Text("plus").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                let help = selected == nil ? "Clique sur un jour pour n'afficher que lui." : "Clique à nouveau dessus pour ne plus l'afficher seul."
                ViewThatFits(in: .horizontal) {
                    Text(help + " Au clavier : Tab, flèches et Entrée.")
                    Text(help)
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .accessibilityHidden(true)
        }
    }
}

final class HeatmapSel: ObservableObject {
    @Published var index: Int?  // under the pointer
    /// Day reached with the keyboard or VoiceOver. A day, not a position: positions change with the width and at midnight.
    @Published var day: String?
    /// The keyboard is in use: the day it reached is shown, with its details. A click hides them.
    @Published var keys = false

    /// When Tab was last pressed. SwiftUI reports the focus late, once `NSApp.currentEvent` is no longer that key.
    private var lastTab = -Double.infinity
    private var monitor: Any?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 48 { self?.lastTab = ProcessInfo.processInfo.systemUptime }
            return event
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// Whether the focus that just changed was moved with Tab.
    var movedWithTab: Bool { ProcessInfo.processInfo.systemUptime - lastTab < 0.5 }
}

/// Follows the pointer, the keyboard and VoiceOver over the calendar. It is a view of its own, so moving around
/// does not redraw every square.
struct HeatmapHover: View {
    let days: [(date: Date, key: String)]
    let details: [String: [(name: String, cost: Double)]]
    let cols: Int
    let selected: String?
    let pick: (Date) -> Void
    @StateObject private var sel = HeatmapSel()
    @FocusState private var focused: Bool

    /// The day the keyboard and VoiceOver act on: the last one reached, else the one shown alone, else today.
    private var current: Int {
        days.firstIndex { $0.key == sel.day } ?? days.firstIndex { $0.key == selected } ?? days.count - 1
    }

    private func spoken(_ i: Int) -> String {
        SpendHeatmap.spoken(days[i].date, rows: details[days[i].key] ?? [], alone: days[i].key == selected)
    }

    private func move(by step: Int) {
        sel.day = days[SpendHeatmap.move(current, by: step, count: days.count)].key
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        // Arrows come with their own modifiers (`.numericPad`): only these three make a shortcut.
        guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
        let steps: [KeyEquivalent: Int] = [.upArrow: -1, .downArrow: 1, .leftArrow: -7, .rightArrow: 7]
        sel.keys = true
        sel.index = nil
        if let step = steps[press.key] {
            move(by: step)
            AccessibilityNotification.Announcement(spoken(current)).post()
        } else if press.phase == .down {
            let i = current
            sel.day = days[i].key  // stays there when the page goes back to the previous period
            AccessibilityNotification.Announcement(days[i].key == selected ? "Retour à la période précédente" : "Seul jour affiché").post()
            pick(days[i].date)
        }
        return .handled  // at either end too, or the page would scroll
    }

    var body: some View {
        Rectangle().fill(Color.clear).contentShape(Rectangle())
            .focusable()
            .focused($focused)
            .focusEffectDisabled()  // the day itself is outlined
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .space], phases: [.down, .repeat]) { press($0) }
            .onChange(of: focused) { _, now in
                // Only Tab shows the outline on arrival: a click, or a window that opens, can also give the focus.
                sel.keys = now && sel.movedWithTab
            }
            .onContinuousHover { phase in
                var i: Int?
                if case .active(let p) = phase { i = SpendHeatmap.index(at: p, cols: cols, count: days.count) }
                if i != sel.index { sel.index = i }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                // The page can move after the first click: the second one of a double-click would pick another day.
                if let e = NSApp.currentEvent, e.type == .leftMouseUp || e.type == .leftMouseDown, e.clickCount > 1 { return }
                if let i = SpendHeatmap.index(at: tap.location, cols: cols, count: days.count) {
                    sel.day = days[i].key
                    sel.keys = false
                    pick(days[i].date)
                }
            })
            .overlay(alignment: .topLeading) {
                if let i = days.firstIndex(where: { $0.key == selected }) { ring(i, width: 2.5).allowsHitTesting(false) }
            }
            .overlay(alignment: .topLeading) {
                if let i = sel.index, i < days.count {
                    tip(i).allowsHitTesting(false)
                } else if focused, sel.keys {
                    tip(current, focus: true).allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Calendrier des dépenses")
            .accessibilityValue(spoken(current))
            .accessibilityHint("Change de jour avec les flèches ou les actions. Active pour n'afficher que ce jour, ou pour revenir.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(by: 1)
                case .decrement: move(by: -1)
                @unknown default: break
                }
            }
            .accessibilityAction { pick(days[current].date) }
            // macOS shows a button, whose value may not be adjustable with VoiceOver: each move is an action too.
            .accessibilityAction(named: "Jour précédent") { move(by: -1) }
            .accessibilityAction(named: "Jour suivant") { move(by: 1) }
            .accessibilityAction(named: "Semaine précédente") { move(by: -7) }
            .accessibilityAction(named: "Semaine suivante") { move(by: 7) }
    }

    func ring(_ i: Int, width: CGFloat, color: Color = .primary, outset: CGFloat = 0) -> some View {
        let cell = SpendHeatmap.cell, step = cell + SpendHeatmap.gap
        return RoundedRectangle(cornerRadius: 3 + outset, style: .continuous)
            .strokeBorder(color, lineWidth: width)
            .padding(-outset)
            .frame(width: cell, height: cell)
            .offset(x: CGFloat(i / 7) * step, y: SpendHeatmap.monthHeight + SpendHeatmap.gap + CGFloat(i % 7) * step)
    }

    func tip(_ i: Int, focus: Bool = false) -> some View {
        let cell = SpendHeatmap.cell, step = cell + SpendHeatmap.gap
        let c = i / 7, r = i % 7, left = c >= cols / 2
        let x = CGFloat(c) * step
        return ZStack(alignment: .topLeading) {
            // Around the square for the keyboard, so it also shows on the day already outlined.
            if focus { ring(i, width: 2, color: .accentColor, outset: 2.5) } else { ring(i, width: 1.5, color: .primary.opacity(0.7)) }
            // Beside the square, on the side with more room, and level with its half of the calendar.
            HoverTip(lines: SpendHeatmap.tipLines(details[days[i].key] ?? []).map { ($0.0, money($0.1)) },
                     title: SpendHeatmap.dayName(days[i].date))
                .fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: left ? .trailing : .leading, vertical: r > 3 ? .bottom : .top))
                .padding(left ? .trailing : .leading, left ? CGFloat(cols) * step - SpendHeatmap.gap - x + 6 : x + cell + 6)
        }
    }
}

// MARK: - Rankings (models, projects) and token mix

final class ExpandState: ObservableObject { @Published var open = false }

func shareText(_ f: Double) -> String {
    f <= 0 ? "0 %" : f < 0.001 ? "<0,1 %" : f < 0.1 ? decimal(f * 100) + " %" : String(format: "%.0f %%", f * 100)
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
                if rows.isEmpty { Text("Aucune donnée.").foregroundStyle(.secondary) }
                ForEach(shown, id: \.row.key) { item in
                    let picked = item.row.key == selection.wrappedValue
                    Button { selection.wrappedValue = picked ? nil : item.row.key } label: {
                        line(item.rank, item.row, lead: lead, total: total, picked: picked)
                    }
                    .buttonStyle(.plain)
                    .help(picked ? "Retirer ce filtre" : "N'afficher que cette ligne")
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityHint(picked ? "Retire le filtre" : "Filtre la page")
                }
                if rows.count > shown.count || (ex.open && rows.count > limit) {
                    Button { withAnimation(reduceMotion ? nil : .snappy) { ex.open.toggle() } } label: {
                        Label(ex.open ? "Afficher moins" : "Afficher \(rows.count - shown.count) de plus",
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
                        Text("≈").foregroundStyle(.orange).help("Prix approché par famille")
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
            ("Entrée", data.reduce(0) { $0 + $1.input }, .blue), ("Sortie", data.reduce(0) { $0 + $1.output }, .orange),
            ("Cache écrit", data.reduce(0) { $0 + $1.cacheWrite }, .purple), ("Cache lu", data.reduce(0) { $0 + $1.cacheRead }, .teal),
        ].sorted { $0.1 > $1.1 }
        let total = parts.reduce(0) { $0 + $1.1 }
        let top = log10(Double(max(parts.first?.1 ?? 1, 1)) + 1)
        return Section_(title: "Répartition des tokens", trailing: compact(total)) {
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
                Text("Barres en échelle logarithmique : sans elle, le cache lu écraserait tout le reste.")
                    .font(.caption).foregroundStyle(.tertiary)
            })
        }
    }
}
