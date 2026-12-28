import Charts
import SwiftUI

// MARK: - Spend chart (4 styles, chosen in Settings › Général)

enum SpendStyle: String, CaseIterable, Identifiable {
    case stacked, cumulative, heatmap, focus
    var id: String { rawValue }
    var label: String {
        switch self {
        case .stacked: tr("Barres et moyenne", "Bars and average")
        case .cumulative: tr("Cumul du mois", "Month to date")
        case .heatmap: tr("Calendrier", "Calendar")
        case .focus: tr("Période en cours", "Current period")
        }
    }
    var detail: String {
        switch self {
        case .stacked: tr("Barres empilées par source ou par modèle, avec la moyenne.", "Bars stacked by source or by model, with the average.")
        case .cumulative: tr("Courbe cumulée du mois, projection et mois dernier.", "Running total for the month, projection and last month.")
        case .heatmap: tr("Un carré par jour, coloré selon la dépense.", "One square per day, colored by spend.")
        case .focus: tr("Barres fines, période en cours en avant, sans les trous.", "Thin bars, current period up front, gaps removed.")
        }
    }
    /// Name on the style buttons above the chart.
    var short: String {
        switch self {
        case .stacked: tr("Barres", "Bars"); case .cumulative: tr("Cumul", "Running total")
        case .heatmap: tr("Calendrier", "Calendar"); case .focus: tr("Période", "Period")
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

/// How long each bar of the spend chart is.
enum SpendGrouping: CaseIterable, Hashable {
    case day, week, month
    var title: String {
        switch self { case .day: tr("Jour", "Day"); case .week: tr("Semaine", "Week"); case .month: tr("Mois", "Month") }
    }
    var unit: Calendar.Component {
        switch self { case .day: .day; case .week: .weekOfYear; case .month: .month }
    }
    /// Between a handful of bars and a few dozen.
    static func suited(days: Int) -> SpendGrouping { days <= 45 ? .day : days <= 240 ? .week : .month }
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
            Text(label).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
            Text(value)
                .font(.ember(big ? 24 : 16, bold: !big))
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
    /// The total of the period and its figures, at the head of the card.
    var facts: SpendFacts? = nil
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
    var grouping: SpendGrouping {
        if let g = ui.grouping { return g }
        let d = ui.period.days()
        guard let first = d.from ?? data.map(\.day).min(), let from = Day.date(first), let to = Day.date(d.to ?? Day.string(Date())) else { return .day }
        return .suited(days: (Calendar.current.dateComponents([.day], from: from, to: to).day ?? 0) + 1)
    }
    var unit: Calendar.Component { grouping.unit }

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
            let name = !split ? tr("Dépense", "Spend") : stacked ? store.providerName(raw) : (topModels.contains(raw) ? modelName(raw) : tr("Autres", "Others"))
            let key = "\(b.timeIntervalSince1970)|\(name)"
            let c = store.totalCost(rs)
            acc[key] = Pt(date: b, source: name, cost: (acc[key]?.cost ?? 0) + c)
            seriesCost[name, default: 0] += c
        }
        var series: [(String, Color)]
        if !split {
            series = [(tr("Dépense", "Spend"), EmberTokens.Colors.accent)]
        } else if stacked {
            let ids = Dictionary(grouping: data, by: \.provider).keys
            series = ids.map { (store.providerName($0), color(for: $0)) }
                .sorted { (seriesCost[$0.0] ?? 0, $1.0) > (seriesCost[$1.0] ?? 0, $0.0) }
        } else {
            let base = color(for: provider ?? "claude")
            let palette = [base, base.opacity(0.62), base.opacity(0.36)]
            var seen = Set<String>()  // two dated versions of a model share a name
            series = topModels.map(modelName).filter { seen.insert($0).inserted }.enumerated().map { ($0.element, palette[$0.offset % palette.count]) }
            if seriesCost[tr("Autres", "Others"), default: 0] > 0 { series.append((tr("Autres", "Others"), EmberTokens.Colors.quiet)) }
        }
        // A point without a legend entry (an tr("Autres", "Others") that costs nothing) would get a color of its own.
        let names = series.map(\.0)
        return (Self.ordered(acc.values.filter { names.contains($0.source) }, by: names), series)
    }

    /// Total per bucket, in date order.
    func totals(_ pts: [Pt]) -> [(date: Date, cost: Double)] {
        Dictionary(grouping: pts, by: \.date).map { ($0.key, $0.value.reduce(0) { $0 + $1.cost }) }.sorted { $0.0 < $1.0 }
    }

    var currentBucket: Date { Calendar.current.dateInterval(of: unit, for: Date())?.start ?? Date() }
    var currentLabel: String { unit == .day ? tr("Aujourd'hui", "Today") : unit == .weekOfYear ? tr("Cette semaine", "This week") : tr("Ce mois-ci", "This month") }

    func stats(_ t: [(date: Date, cost: Double)]) -> (cur: Double, avg: Double) {
        let cur = t.first { $0.date == currentBucket }?.cost ?? 0
        let past = t.filter { $0.date != currentBucket && $0.cost > 0 }
        return (cur, past.isEmpty ? 0 : past.reduce(0) { $0 + $1.cost } / Double(past.count))
    }

    func deltaText(_ cur: Double, _ avg: Double) -> (String, Color) {
        guard avg > 0 else { return ("—", EmberTokens.Colors.muted) }
        let d = (cur - avg) / avg * 100
        return ((String(format: "%@%.0f", d >= 0 ? "+" : "−", abs(d)) + Lang.percent), d > 25 ? EmberTokens.Colors.danger : d < -25 ? EmberTokens.Colors.success : .primary)
    }

    // MARK: body

    var body: some View {
        Section_(title: tr("Valeur consommée", "Value used"), trailing: ui.period.heroName + tr(", au prix de l'API", ", at API prices"),
                 help: CardHelp.text(for: tr("Dépense équiv. API", "Spend, API equiv."))) {
            AnyView(VStack(alignment: .leading, spacing: 14) {
                if let facts { SpendHeader(spend: facts) }
                switch style {
                case .stacked: stackedView
                case .cumulative: cumulativeView
                case .heatmap: heatmapView
                case .focus: focusView
                }
                // The style and the grouping, always in view: no trip to the settings.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { stylePicker; Spacer(minLength: 0); modePicker }
                    VStack(alignment: .leading, spacing: 8) { stylePicker; modePicker }
                }
            })
        }
    }

    @ViewBuilder var stylePicker: some View {
        if styleOverride == nil {
            PillPicker(title: tr("Type de graphique", "Chart type"), options: SpendStyle.allCases,
                       selection: Binding { style } set: { styleRaw = $0.rawValue }, compact: true) { $0.short }
                .help(style.detail)
        }
    }

    @ViewBuilder var modePicker: some View {
        HStack(spacing: 8) {
            if style == .stacked || style == .focus {
                PillPicker(title: tr("Regrouper par", "Group by"), options: SpendGrouping.allCases,
                           selection: Binding { grouping } set: { ui.grouping = $0 }, compact: true) { $0.title }
            }
            if style == .stacked { DayNoteButton() }
        }
    }

    var empty: some View {
        Text(tr("Aucune donnée sur cette période.", "No data for this period.")).foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity, minHeight: 160)
    }

    // MARK: 1. stacked bars + average

    @ViewBuilder var stackedView: some View {
        let (pts, series) = points(split: true)
        let avg = stats(totals(pts)).avg
        let ends = Self.ends(pts)
        // The colours of the chart, with what each one cost.
        if series.count > 1 {
            FlowLegend(items: series.map { name, color in (name, color, money(pts.reduce(0) { $0 + ($1.source == name ? $1.cost : 0) })) })
        }
        if pts.isEmpty { empty } else {
            Chart {
                ForEach(pts) { p in
                    BarMark(x: .value("Date", p.date, unit: unit), y: .value("USD", p.cost), width: .ratio(0.62))
                        .foregroundStyle(by: .value("Source", p.source))
                        .clipShape(Self.barShape(top: ends.top.contains(p.id), bottom: ends.bottom.contains(p.id)))
                        .accessibilityLabel(bucketText(p.date) + ", " + p.source)
                        .accessibilityValue(money(p.cost))
                }
                if avg > 0 {
                    RuleMark(y: .value(tr("Moyenne", "Average"), avg))
                        .foregroundStyle(EmberTokens.Colors.muted)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .accessibilityLabel(tr("Moyenne", "Average"))
                        .accessibilityValue(money(avg))
                }
                ForEach(noteBuckets(pts), id: \.date) { n in
                    RuleMark(x: .value("Date", n.date, unit: unit))
                        .foregroundStyle(EmberTokens.Colors.info.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                        .annotation(position: .top, spacing: 2) {
                            Image(systemName: "note.text").font(.system(size: 9)).foregroundStyle(EmberTokens.Colors.info)
                        }
                        .accessibilityLabel(tr("Note", "Note") + ", " + bucketText(n.date))
                        .accessibilityValue(n.texts.joined(separator: ", "))
                }
                hoverRule()
            }
            .chartForegroundStyleScale(domain: series.map(\.0), range: series.map(\.1))
            .chartLegend(.hidden)
            .chartYAxis { quietAxis }
            .chartXAxis {
                AxisMarks(values: Self.labelled(pts.map(\.date))) { v in
                    AxisValueLabel(anchor: .topLeading) {
                        if let d = v.as(Date.self) {
                            Text(d.formatted(unit == .month ? Date.FormatStyle(locale: Lang.locale).month(.abbreviated) : Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)))
                                .font(.caption2).foregroundStyle(EmberTokens.Colors.muted).fixedSize()
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                ChartTipLayer(proxy: proxy, picked: $hover.date, snap: { bucket($0, in: pts) }, tip: { bucketTip($0, pts) })
            }
            .frame(height: 220)
        }
    }

    /// First and last piece of each bar, the only ones with round corners.
    static func ends(_ pts: [Pt]) -> (top: Set<String>, bottom: Set<String>) {
        var top: [Date: String] = [:], bottom: [Date: String] = [:]
        for p in pts where p.cost > 0 {
            if bottom[p.date] == nil { bottom[p.date] = p.id }
            top[p.date] = p.id
        }
        return (Set(top.values), Set(bottom.values))
    }

    static func barShape(top: Bool, bottom: Bool) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: top ? 5 : 0, bottomLeadingRadius: bottom ? 4 : 0,
                               bottomTrailingRadius: bottom ? 4 : 0, topTrailingRadius: top ? 5 : 0, style: .continuous)
    }

    /// The bars whose date is written: five at most, evenly spread, none too close to the right edge.
    static func labelled(_ dates: [Date]) -> [Date] {
        let all = Set(dates).sorted(), step = max(1, Int((Double(all.count) / 5).rounded(.up)))
        return all.enumerated().filter { $0.offset % step == 0 && (step == 1 || $0.offset + step / 2 < all.count) }.map(\.element)
    }

    /// Faint lines and small amounts: the bars speak first.
    @AxisContentBuilder var quietAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
            AxisGridLine().foregroundStyle(EmberTokens.Colors.track.opacity(0.7))
            AxisValueLabel {
                if let d = v.as(Double.self) { Text(amount(d, digits: d.rounded() == d ? 0 : 2)).font(.caption2).foregroundStyle(EmberTokens.Colors.muted) }
            }
        }
    }

    /// The notes of the days the chart shows, gathered by bucket.
    func noteBuckets(_ pts: [Pt]) -> [(date: Date, texts: [String])] {
        guard !store.dayNotes.isEmpty, let first = pts.first?.date, let last = pts.last?.date else { return [] }
        let cal = Calendar.current
        let end = cal.dateInterval(of: unit, for: last)?.end ?? last
        var out: [Date: [String]] = [:]
        for n in DayNotes.between(store.dayNotes, from: Day.string(first), to: Day.string(end)) {
            guard let d = Day.date(n.day) else { continue }
            out[cal.dateInterval(of: unit, for: d)?.start ?? d, default: []].append(n.text)
        }
        return out.map { (date: $0.key, texts: $0.value) }.sorted { $0.date < $1.date }
    }

    func bucketText(_ d: Date) -> String {
        let fmt: Date.FormatStyle = unit == .month ? Date.FormatStyle(locale: Lang.locale).month(.wide).year() : Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated).year()
        return (unit == .weekOfYear ? tr("Semaine du ", "Week of ") : "") + d.formatted(fmt)
    }

    /// Start of the bar under the pointer; nil where nothing was spent.
    func bucket(_ d: Date, in pts: [Pt]) -> Date? {
        let b = Calendar.current.dateInterval(of: unit, for: d)?.start ?? d
        return pts.contains { $0.date == b } ? b : nil
    }

    func bucketTip(_ b: Date, _ pts: [Pt]) -> HoverTip? {
        let rows = pts.filter { $0.date == b }.sorted { ($0.cost, $1.source) > ($1.cost, $0.source) }
        guard !rows.isEmpty else { return nil }
        return HoverTip(lines: (rows.count > 1 ? [("Total", money(rows.reduce(0) { $0 + $1.cost }))] : [])
                        + rows.map { ($0.source, money($0.cost)) }
                        + (noteBuckets(pts).first { $0.date == b }?.texts ?? []).map { (tr("Note", "Note"), String($0.prefix(40))) },
                        title: bucketText(b))
    }

    @ChartContentBuilder func hoverRule() -> some ChartContent {
        if let b = hover.date {
            RuleMark(x: .value("Date", b, unit: unit)).foregroundStyle(Color.primary.opacity(0.25))
        }
    }

    // MARK: 4. thin bars, current period highlighted, empty periods collapsed

    @ViewBuilder var focusView: some View {
        let t = totals(points(split: false).pts).filter { $0.cost > 0 }
        let multiYear = (t.last.map { $0.date.timeIntervalSince(t.first!.date) } ?? 0) > 330 * 86400
        let label: (Date) -> String = { d in
            switch unit {
            case .month: d.formatted(Date.FormatStyle(locale: Lang.locale).month(.abbreviated).year(.twoDigits))
            default: multiYear ? d.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated).year(.twoDigits)) : d.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated))
            }
        }
        let rows = t.map { (label: label($0.date), date: $0.date, cost: $0.cost) }
        let cur = rows.first { $0.date == currentBucket }
        let best = rows.max { $0.cost < $1.cost }
        let step = max(1, Int((Double(rows.count) / 10).rounded(.up)))
        let shown = Set(rows.enumerated().filter { $0.offset % step == 0 || $0.offset == rows.count - 1 }.map(\.element.label))
        HStack(alignment: .bottom, spacing: 24) {
            ChartStat(label: currentLabel, value: money(cur?.cost ?? 0), big: true, tint: EmberTokens.Colors.accent)
            if let best { ChartStat(label: tr("Record", "Best"), value: money(best.cost) + " · " + best.label) }
            ChartStat(label: tr("Périodes actives", "Active periods"), value: "\(rows.count)")
            Spacer()
        }
        if rows.isEmpty { empty } else {
            Chart {
                ForEach(rows, id: \.label) { r in
                    let isCur = r.date == currentBucket
                    BarMark(x: .value(tr("Période", "Period"), r.label), y: .value("USD", r.cost), width: .ratio(0.45))
                        .foregroundStyle(isCur ? EmberTokens.Colors.accent : EmberTokens.Colors.accent.opacity(sel.label == r.label ? 0.75 : 0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .accessibilityLabel(bucketText(r.date))
                        .accessibilityValue(money(r.cost))
                        .annotation(position: .top, spacing: 3) {
                            if isCur {
                                Text(money(r.cost)).font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(EmberTokens.Colors.accent)
                            }
                        }
                }
            }
            .chartOverlay { proxy in
                ChartTipLayer(proxy: proxy, picked: $sel.label, snap: { $0 }, tip: { l in
                    rows.first { $0.label == l }.map { HoverTip(lines: [(tr("Dépense", "Spend"), money($0.cost))], title: bucketText($0.date)) }
                })
            }
            .chartXAxis {
                AxisMarks(values: rows.map(\.label).filter { shown.contains($0) }) { _ in AxisValueLabel() }
            }
            .frame(height: 220)
            if unit != .day && rows.count < (t.isEmpty ? 0 : spanCount(t)) {
                Text(tr("Les périodes sans dépense sont repliées.", "Periods with no spend are folded away.")).font(.caption).foregroundStyle(EmberTokens.Colors.faint)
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
            ChartStat(label: tr("Dépensé ce mois", "Spent this month"), value: money(spent), big: true)
            ChartStat(label: tr("Projection fin de mois", "Month-end projection"), value: money(proj), tint: budget > 0 && proj > budget ? EmberTokens.Colors.danger : .primary)
            if f.hasRange { ChartStat(label: tr("Fourchette probable", "Likely range"), value: "\(money(f.low)) – \(money(f.high))") }
            ChartStat(label: tr("vs même date le mois dernier", "vs same day last month"), value: dt, tint: dc)
            if budget > 0 { ChartStat(label: "Budget", value: money(budget)) }
            Spacer()
        }
        Chart {
            ForEach(m.prev, id: \.0) { p in
                LineMark(x: .value(tr("Jour", "Day"), p.0), y: .value("USD", p.1), series: .value(tr("Série", "Series"), tr("Mois dernier", "Last month")))
                    .foregroundStyle(EmberTokens.Colors.quiet)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
            }
            ForEach(m.cur, id: \.0) { p in
                AreaMark(x: .value(tr("Jour", "Day"), p.0), y: .value("USD", p.1))
                    .foregroundStyle(LinearGradient(colors: [EmberTokens.Colors.accent.opacity(0.28), EmberTokens.Colors.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value(tr("Jour", "Day"), p.0), y: .value("USD", p.1), series: .value(tr("Série", "Series"), tr("Ce mois", "This month")))
                    .foregroundStyle(EmberTokens.Colors.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if m.today < m.days && f.hasRange {
                ForEach([(m.today, spent, spent), (m.days, f.low, f.high)], id: \.0) { p in
                    AreaMark(x: .value(tr("Jour", "Day"), p.0), yStart: .value(tr("Bas", "Low"), p.1), yEnd: .value(tr("Haut", "High"), p.2), series: .value(tr("Série", "Series"), tr("Fourchette", "Range")))
                        .foregroundStyle(EmberTokens.Colors.accent.opacity(0.12))
                }
            }
            if m.today < m.days {
                ForEach([(m.today, spent), (m.days, proj)], id: \.0) { p in
                    LineMark(x: .value(tr("Jour", "Day"), p.0), y: .value("USD", p.1), series: .value(tr("Série", "Series"), "Projection"))
                        .foregroundStyle(EmberTokens.Colors.accent.opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
                }
            }
            PointMark(x: .value(tr("Jour", "Day"), m.today), y: .value("USD", spent)).foregroundStyle(EmberTokens.Colors.accent).symbolSize(45)
            if budget > 0 {
                RuleMark(y: .value("Budget", budget))
                    .foregroundStyle(EmberTokens.Colors.danger.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("budget " + money(budget)).font(.caption2).foregroundStyle(EmberTokens.Colors.muted)
                    }
            }
            if let d = sel.day {
                RuleMark(x: .value(tr("Jour", "Day"), d)).foregroundStyle(Color.primary.opacity(0.25))
            }
        }
        .chartOverlay { proxy in
            ChartTipLayer(proxy: proxy, picked: $sel.day, snap: { dayTip($0, cur: m.cur, prev: m.prev) == nil ? nil : $0 },
                          tip: { dayTip($0, cur: m.cur, prev: m.prev) })
        }
        .chartXScale(domain: 0...max(m.days, m.prev.count - 1))
        .chartXAxis { AxisMarks(values: [1, 8, 15, 22, m.days]) { v in AxisGridLine(); AxisValueLabel { Text("\(v.as(Int.self) ?? 0)") } } }
        .frame(height: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Dépense cumulée du mois", "Month-to-date spend"))
        .accessibilityValue(spokenMonth(spent: spent, today: m.today, days: m.days, forecast: f,
                                        lastMonth: m.prev.last?.1, budget: budget))
        HStack(spacing: 14) {
            legend(EmberTokens.Colors.accent, tr("Ce mois", "This month"))
            legend(EmberTokens.Colors.accent.opacity(0.8), f.hasRange ? tr("Projection et fourchette", "Projection and range") : "Projection", dashed: true)
            legend(EmberTokens.Colors.quiet, tr("Mois dernier", "Last month"))
        }
    }

    /// Spend up to day `d`, this month and last month; nil when neither reached it.
    func dayTip(_ d: Int, cur: [(Int, Double)], prev: [(Int, Double)]) -> HoverTip? {
        let c = cur.first { $0.0 == d }?.1, p = prev.first { $0.0 == d }?.1
        guard c != nil || p != nil else { return nil }
        return HoverTip(lines: (c.map { [(tr("Ce mois", "This month"), money($0))] } ?? []) + (p.map { [(tr("Mois dernier", "Last month"), money($0))] } ?? []),
                        title: tr("Jour \(d)", "Day \(d)"))
    }

    /// What VoiceOver reads for the month chart, built in steps: one long expression is too slow to type-check.
    func spokenMonth(spent: Double, today: Int, days: Int, forecast f: MonthForecast, lastMonth: Double?, budget: Double) -> String {
        var s = tr("\(money(spent)) au jour \(today) sur \(days). Projection : \(money(f.value))", "\(money(spent)) on day \(today) of \(days). Projection: \(money(f.value))")
        s += f.hasRange ? tr(", probablement entre \(money(f.low)) et \(money(f.high)).", ", probably between \(money(f.low)) and \(money(f.high)).") : "."
        if let last = lastMonth { s += tr(" Mois dernier : \(money(last)) au total.", " Last month: \(money(last)) in total.") }
        if budget > 0 { s += tr(" Budget : \(money(budget)).", " Budget: \(money(budget)).") }
        return s
    }

    func legend(_ c: Color, _ t: String, dashed: Bool = false) -> some View {
        HStack(spacing: 5) {
            Path { p in p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: 14, y: 1)) }
                .stroke(c, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                .frame(width: 14, height: 2)
            Text(t).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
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
            Dictionary(grouping: day) { stacked ? store.providerName($0.provider) : modelName($0.model) }
                .map { (name: $0.key, cost: store.totalCost($0.value)) }
        }
        SpendHeatmap(details: details, selected: ui.period.onlyDay) { ui.pick($0) }
    }
}

/// Names of the colours of a chart with their amounts, on as many lines as needed.
struct FlowLegend: View {
    let items: [(name: String, color: Color, value: String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 240), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 5) {
            ForEach(items, id: \.name) { i in
                HStack(spacing: 6) {
                    Circle().fill(i.color).frame(width: 9, height: 9)
                    Text(i.name).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).truncationMode(.middle)
                    Text(i.value).monospacedDigit().lineLimit(1).fixedSize()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
