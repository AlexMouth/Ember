import Charts
import SwiftUI

/// Two periods side by side: totals, then what changed by AI, by project and by model.
enum Comparison {
    /// A stretch of days, both ends included.
    struct Span: Equatable, Hashable {
        var from: Date
        var to: Date
        var name: String = ""

        var days: (from: String, to: String) { (Day.string(min(from, to)), Day.string(max(from, to))) }
        var filter: UsageFilter { let d = days; return UsageFilter(from: d.from, to: d.to) }
        /// Still running: its last day is today or later.
        func inProgress(now: Date = Date()) -> Bool { days.to >= Day.string(now) }
        /// Days counted, both ends included.
        var length: Int {
            let cal = Calendar.current
            return (cal.dateComponents([.day], from: cal.startOfDay(for: min(from, to)), to: cal.startOfDay(for: max(from, to))).day ?? 0) + 1
        }
        /// "12 oct. – 3 nov." when it has no name of its own.
        var label: String {
            if !name.isEmpty { return name }
            let f = Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)
            let d = days
            return d.from == d.to ? min(from, to).formatted(f) : min(from, to).formatted(f) + " – " + max(from, to).formatted(f)
        }
    }

    struct Totals: Equatable {
        var cost: Double = 0
        var tokens: Int = 0
        var messages: Int = 0
        var activeDays: Int = 0
        var perDay: Double { activeDays > 0 ? cost / Double(activeDays) : 0 }
    }

    struct Line: Equatable, Identifiable {
        var key: String
        var name: String
        var a: Double = 0
        var b: Double = 0
        var id: String { key }
        var gap: Double { b - a }
    }

    struct Result: Equatable {
        var a = Totals(), b = Totals()
        var ais: [Line] = [], projects: [Line] = [], models: [Line] = []
    }

    nonisolated static func totals(_ rs: [UsageRecord], cost: (UsageRecord) -> Double) -> Totals {
        var t = Totals()
        var days = Set<String>()
        for r in rs {
            let c = cost(r)
            t.cost += c
            t.tokens += r.totalTokens
            t.messages += r.messages
            if c > 0 || r.totalTokens > 0 { days.insert(r.day) }
        }
        t.activeDays = days.count
        return t
    }

    /// Lines in both periods, the biggest gap first; the smallest are left out.
    nonisolated static func lines(_ a: [UsageRecord], _ b: [UsageRecord], key: (UsageRecord) -> String,
                                  name: (String) -> String, cost: (UsageRecord) -> Double, top: Int = 8) -> [Line] {
        var acc: [String: Line] = [:]
        for r in a { let k = key(r); guard !k.isEmpty else { continue }; acc[k, default: Line(key: k, name: name(k))].a += cost(r) }
        for r in b { let k = key(r); guard !k.isEmpty else { continue }; acc[k, default: Line(key: k, name: name(k))].b += cost(r) }
        return acc.values.filter { $0.a > 0.005 || $0.b > 0.005 }
            .sorted { (abs($0.gap), $1.name) > (abs($1.gap), $0.name) }
            .prefix(top).map { $0 }
    }

    nonisolated static func make(a: [UsageRecord], b: [UsageRecord], cost: (UsageRecord) -> Double,
                                 aiName: (String) -> String, projectName: (String) -> String) -> Result {
        Result(a: totals(a, cost: cost), b: totals(b, cost: cost),
               ais: lines(a, b, key: \.provider, name: aiName, cost: cost),
               projects: lines(a, b, key: { $0.projectKey.isEmpty ? $0.project : $0.projectKey }, name: projectName, cost: cost),
               models: lines(a, b, key: \.model, name: modelName, cost: cost))
    }

    /// Spend added up day after day over a period, up to today. The first value is its first day.
    nonisolated static func running(_ rs: [UsageRecord], over span: Span, now: Date = Date(), calendar cal: Calendar = .current,
                                    cost: (UsageRecord) -> Double) -> [Double] {
        var byDay: [String: Double] = [:]
        for r in rs { byDay[r.day, default: 0] += cost(r) }
        let last = min(span.days.to, Day.string(now))
        var out: [Double] = [], sum = 0.0, day = min(span.from, span.to)
        while Day.string(day) <= last, out.count < 3660 {
            sum += byDay[Day.string(day)] ?? 0
            out.append(sum)
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out
    }

    /// B against A in one sentence. While one of them is still running, both stop at the same number of days.
    nonisolated static func verdict(a: [Double], b: [Double], name: String, partial: Bool) -> String {
        let n = min(a.count, b.count)
        guard n > 0 else { return tr("Rien à comparer", "Nothing to compare") }
        let before = partial ? a[n - 1] : a.last ?? 0, after = partial ? b[n - 1] : b.last ?? 0
        let when = partial ? tr(", au même stade", ", at the same point") : ""
        guard before > 0 else { return after > 0 ? tr("Aucune dépense sur « \(name) »", "No spend over “\(name)”") : tr("Aucune dépense sur ces deux périodes", "No spend in either period") }
        let change = after / before - 1
        if abs(change) < 0.03 { return tr("Presque autant que « \(name) »\(when)", "About the same as “\(name)”\(when)") }
        if after / before >= 3 { return tr("\(Int((after / before).rounded())) fois plus que « \(name) »\(when)", "\(Int((after / before).rounded())) times “\(name)”\(when)") }
        return change > 0 ? tr("\(pct(change * 100)) de plus que « \(name) »\(when)", "\(pct(change * 100)) more than “\(name)”\(when)")
            : tr("\(pct(-change * 100)) de moins que « \(name) »\(when)", "\(pct(-change * 100)) less than “\(name)”\(when)")
    }

    /// Ready-made periods: months, weeks, and the same week a month earlier.
    nonisolated static func presets(now: Date = Date(), calendar cal: Calendar = .current) -> [Span] {
        var out: [Span] = []
        let monthName = Date.FormatStyle(locale: Lang.locale).month(.wide).year()
        if let month = cal.dateInterval(of: .month, for: now) {
            out.append(Span(from: month.start, to: now, name: tr("Ce mois-ci", "This month")))
            for back in 1...12 {
                guard let start = cal.date(byAdding: .month, value: -back, to: month.start),
                      let end = cal.date(byAdding: .day, value: -1, to: cal.date(byAdding: .month, value: 1, to: start) ?? start) else { continue }
                let name = back == 1 ? tr("Mois dernier", "Last month") + " (" + start.formatted(monthName) + ")" : start.formatted(monthName)
                out.append(Span(from: start, to: end, name: name.prefix(1).uppercased() + name.dropFirst()))
            }
        }
        if let week = cal.dateInterval(of: .weekOfYear, for: now) {
            out.append(Span(from: week.start, to: now, name: tr("Cette semaine", "This week")))
            if let s = cal.date(byAdding: .weekOfYear, value: -1, to: week.start), let e = cal.date(byAdding: .day, value: 6, to: s) {
                out.append(Span(from: s, to: e, name: tr("Semaine dernière", "Last week")))
            }
            // The week, Monday to Sunday, that held this day a month ago.
            if let back = cal.date(byAdding: .month, value: -1, to: now), let s = cal.dateInterval(of: .weekOfYear, for: back)?.start,
               let e = cal.date(byAdding: .day, value: 6, to: s) {
                out.append(Span(from: s, to: e, name: tr("Même semaine le mois dernier", "Same week last month")))
            }
        }
        return out
    }
}

extension Store {
    func comparison(_ a: Comparison.Span, _ b: Comparison.Span) -> Comparison.Result {
        Comparison.make(a: filtered(a.filter), b: filtered(b.filter), cost: cost,
                        aiName: providerName, projectName: projectName)
    }
}

/// The two periods chosen, kept while the window stays open.
@MainActor final class CompareState: ObservableObject {
    @Published var a: Comparison.Span
    @Published var b: Comparison.Span
    init() {
        let p = Comparison.presets()
        a = p.count > 1 ? p[1] : Comparison.Span(from: Date(), to: Date())
        b = p.first ?? Comparison.Span(from: Date(), to: Date())
    }
}

/// The page where two periods are chosen and set side by side.
struct ComparePage: View {
    @EnvironmentObject var store: Store
    @StateObject private var state = CompareState()
    var a: Comparison.Span { state.a }
    var b: Comparison.Span { state.b }

    var body: some View {
        let r = store.comparison(a, b)
        VStack(alignment: .leading, spacing: gridSpacing) {
            hero
            totals(r)
            SplitRow(shares: [1, 1]) {
                table(tr("Par IA", "By AI"), r.ais, ai: true)
                table(tr("Par projet", "By project"), r.projects)
            }
            table(tr("Par modèle", "By model"), r.models)
        }
    }

    /// The gap in one sentence, the two periods, then both curves.
    var hero: some View {
        let ra = Comparison.running(store.filtered(a.filter), over: a, cost: store.cost)
        let rb = Comparison.running(store.filtered(b.filter), over: b, cost: store.cost)
        let partial = a.inProgress() != b.inProgress()
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Comparison.verdict(a: ra, b: rb, name: a.label.components(separatedBy: " (")[0], partial: partial)).font(EmberTokens.Typography.verdict).tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if a.inProgress() || b.inProgress() {
                    Text(tr("Une période est encore en cours : regarde surtout la moyenne par jour actif.", "A period is still running: look mostly at the average per active day."))
                        .font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            SplitRow(shares: [1, 1], breakpoint: 560, spacing: 12) {
                SpanPicker(title: "A", span: $state.a)
                SpanPicker(title: "B", span: $state.b)
            }
            if max(ra.count, rb.count) > 1 { curves(ra, rb) }
        }
        .padding(26).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }

    func curves(_ ra: [Double], _ rb: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(Array(rb.enumerated()), id: \.offset) { p in
                    AreaMark(x: .value("d", p.offset + 1), y: .value("v", p.element))
                        .foregroundStyle(LinearGradient(colors: [EmberTokens.Colors.accent.opacity(0.42), EmberTokens.Colors.accent.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(ra.enumerated()), id: \.offset) { p in
                    LineMark(x: .value("d", p.offset + 1), y: .value("v", p.element), series: .value("s", "a"))
                        .foregroundStyle(EmberTokens.Colors.muted).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(rb.enumerated()), id: \.offset) { p in
                    LineMark(x: .value("d", p.offset + 1), y: .value("v", p.element), series: .value("s", "b"))
                        .foregroundStyle(LinearGradient(colors: EmberTokens.Colors.hotGauge, startPoint: .leading, endPoint: .trailing))
                        .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
                }
                if let last = rb.last {
                    PointMark(x: .value("d", rb.count), y: .value("v", last)).foregroundStyle(.white).symbolSize(170)
                    PointMark(x: .value("d", rb.count), y: .value("v", last)).foregroundStyle(EmberTokens.Colors.hot).symbolSize(90)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { v in
                    AxisValueLabel { if let d = v.as(Int.self), d > 0 { Text(tr("jour \(d)", "day \(d)")).font(.caption).foregroundStyle(EmberTokens.Colors.muted) } }
                }
            }
            .frame(height: 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Dépense cumulée jour après jour", "Spend added up day after day"))
            .accessibilityValue("\(a.label) : \(money(ra.last ?? 0)), \(b.label) : \(money(rb.last ?? 0))")
            HStack(spacing: 18) {
                key(b.label, money(rb.last ?? 0), dashed: false)
                key(a.label, money(ra.last ?? 0), dashed: true)
            }
            .accessibilityHidden(true)
        }
    }

    private func key(_ name: String, _ value: String, dashed: Bool) -> some View {
        HStack(spacing: 7) {
            UsualLine().stroke(dashed ? EmberTokens.Colors.muted : EmberTokens.Colors.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: dashed ? [1, 5] : []))
                .frame(width: 20, height: 3)
            Text(name).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1)
            Text(value).monospacedDigit().fontWeight(.semibold)
        }
        .font(.callout)
    }

    func totals(_ r: Comparison.Result) -> some View {
        Section_(title: tr("Ensemble", "Overall")) {
            AnyView(VStack(spacing: 8) {
                header
                Hairline()
                total(tr("Dépense", "Spend"), money(r.a.cost), money(r.b.cost), r.a.cost, r.b.cost)
                total("Tokens", compact(r.a.tokens), compact(r.b.tokens), Double(r.a.tokens), Double(r.b.tokens))
                total("Messages", "\(r.a.messages)", "\(r.b.messages)", Double(r.a.messages), Double(r.b.messages))
                total(tr("Jours actifs", "Active days"), "\(r.a.activeDays)", "\(r.b.activeDays)", Double(r.a.activeDays), Double(r.b.activeDays), costly: false)
                total(tr("Par jour actif", "Per active day"), money(r.a.perDay), money(r.b.perDay), r.a.perDay, r.b.perDay)
            })
        }
    }

    var header: some View {
        HStack {
            Text("")
            Spacer()
            Text(a.label).lineLimit(1).frame(width: 130, alignment: .trailing)
            Text(b.label).lineLimit(1).frame(width: 130, alignment: .trailing)
            Text(tr("Écart", "Change")).frame(width: 70, alignment: .trailing)
        }
        .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
    }

    func total(_ title: String, _ va: String, _ vb: String, _ na: Double, _ nb: Double, costly: Bool = true) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(va).monospacedDigit().frame(width: 130, alignment: .trailing)
            Text(vb).monospacedDigit().frame(width: 130, alignment: .trailing)
            gap(na, nb, costly: costly).frame(width: 70, alignment: .trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    /// "+12 %" in red when spending rises, green when it falls; "nouveau" when A had nothing.
    func gap(_ a: Double, _ b: Double, costly: Bool = true) -> some View {
        let text = a > 0 ? ChangeText.amount(b, a) : b > 0 ? tr("nouveau", "new") : "—"
        let color: Color = !costly || a <= 0 || abs(b / a - 1) < 0.05 ? EmberTokens.Colors.muted : b > a ? EmberTokens.Colors.danger : EmberTokens.Colors.success
        return Text(text).monospacedDigit().foregroundStyle(color)
    }

    func table(_ title: String, _ lines: [Comparison.Line], ai: Bool = false) -> some View {
        Section_(title: title, trailing: tr("plus gros écarts", "biggest changes")) {
            AnyView(VStack(spacing: 8) {
                if lines.isEmpty {
                    Text(tr("Rien sur ces deux périodes.", "Nothing in either period.")).foregroundStyle(EmberTokens.Colors.muted).font(.callout)
                } else {
                    HStack {
                        Spacer()
                        Text("A").frame(width: 70, alignment: .trailing)
                        Text("B").frame(width: 70, alignment: .trailing)
                        Text(tr("Écart", "Change")).frame(width: 70, alignment: .trailing)
                    }
                    .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    ForEach(lines) { l in
                        Hairline()
                        HStack {
                            if ai { Circle().fill(color(for: l.key)).frame(width: 10, height: 10) }
                            Text(l.name).lineLimit(1).truncationMode(.middle).help(l.name)
                            Spacer(minLength: 8)
                            Text(money(l.a)).monospacedDigit().frame(width: 70, alignment: .trailing)
                            Text(money(l.b)).monospacedDigit().frame(width: 70, alignment: .trailing)
                            gap(l.a, l.b).frame(width: 70, alignment: .trailing)
                        }
                        .font(.callout)
                        .accessibilityElement(children: .combine)
                    }
                }
            })
        }
    }
}

/// Picks one period: a ready-made one from the menu, or any two dates.
struct SpanPicker: View {
    let title: String
    @Binding var span: Comparison.Span

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(EmberTokens.Typography.cardTitle).frame(width: 26, height: 26)
                    .background(EmberTokens.Colors.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Menu(span.label) {
                    ForEach(Comparison.presets(), id: \.self) { p in Button(p.name) { span = p } }
                }
                .fixedSize()
            }
            HStack(spacing: 8) {
                Text(tr("Du", "From")).fixedSize()
                DatePicker(tr("Début", "Start"), selection: date(\.from), in: ...Date(), displayedComponents: .date)
                Text(tr("au", "to")).fixedSize()
                DatePicker(tr("Fin", "End"), selection: date(\.to), in: ...Date(), displayedComponents: .date)
            }
            .labelsHidden().datePickerStyle(.compact)
            Text(tr("\(span.length) jours", "\(span.length) days")).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard(radius: EmberTokens.cornerRadius)
    }

    /// Changing a date by hand drops the ready-made name.
    func date(_ key: WritableKeyPath<Comparison.Span, Date>) -> Binding<Date> {
        Binding(get: { span[keyPath: key] }, set: { span[keyPath: key] = $0; span.name = "" })
    }
}
