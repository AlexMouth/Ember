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
            HStack(alignment: .top, spacing: gridSpacing) {
                SpanPicker(title: "A", span: $state.a)
                SpanPicker(title: "B", span: $state.b)
            }
            if a.inProgress() || b.inProgress() {
                Label(tr("Une période est encore en cours : regarde surtout la moyenne par jour actif.", "A period is still running: look mostly at the average per active day."),
                      systemImage: "clock").font(.caption).foregroundStyle(.secondary)
            }
            totals(r)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)],
                      alignment: .leading, spacing: gridSpacing) {
                table(tr("Par IA", "By AI"), r.ais)
                table(tr("Par projet", "By project"), r.projects)
            }
            table(tr("Par modèle", "By model"), r.models)
        }
    }

    func totals(_ r: Comparison.Result) -> some View {
        Section_(title: tr("Ensemble", "Overall")) {
            AnyView(VStack(spacing: 8) {
                header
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
        .font(.caption).foregroundStyle(.secondary)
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
        let color: Color = !costly || a <= 0 || abs(b / a - 1) < 0.05 ? .secondary : b > a ? .red : .green
        return Text(text).monospacedDigit().foregroundStyle(color)
    }

    func table(_ title: String, _ lines: [Comparison.Line]) -> some View {
        Section_(title: title, trailing: tr("plus gros écarts", "biggest changes")) {
            AnyView(VStack(spacing: 8) {
                if lines.isEmpty {
                    Text(tr("Rien sur ces deux périodes.", "Nothing in either period.")).foregroundStyle(.secondary).font(.callout)
                } else {
                    HStack {
                        Spacer()
                        Text("A").frame(width: 70, alignment: .trailing)
                        Text("B").frame(width: 70, alignment: .trailing)
                        Text(tr("Écart", "Change")).frame(width: 70, alignment: .trailing)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    ForEach(lines) { l in
                        HStack {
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
                Text(title).font(.headline).frame(width: 22, height: 22)
                    .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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
            Text(tr("\(span.length) jours", "\(span.length) days")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    /// Changing a date by hand drops the ready-made name.
    func date(_ key: WritableKeyPath<Comparison.Span, Date>) -> Binding<Date> {
        Binding(get: { span[keyPath: key] }, set: { span[keyPath: key] = $0; span.name = "" })
    }
}
