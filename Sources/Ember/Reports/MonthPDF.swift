import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

/// The numbers of one month, for a one-page PDF report.
struct MonthPDFData: Equatable {
    struct Part: Equatable { var key: String; var name: String; var cost: Double }

    var month: Date
    /// "yyyy-MM".
    var key: String
    var total: Double
    var tokens: Int
    /// Against the month before; nil without one.
    var change: String?
    /// Every day of the month, empty ones included.
    var days: [(date: Date, cost: Double)]
    var ais: [Part]
    var projects: [Part]
    var models: [Part]
    var busiest: (date: Date, cost: Double)?
    var subscription: SubscriptionValue?
    /// The month is not over yet.
    var inProgress: Bool
    /// Notes written on days of the month, in date order.
    var notes: [(day: String, text: String)] = []

    static func == (a: Self, b: Self) -> Bool {
        a.key == b.key && a.total == b.total && a.tokens == b.tokens && a.change == b.change && a.ais == b.ais
            && a.projects == b.projects && a.models == b.models && a.days.map(\.cost) == b.days.map(\.cost)
            && a.busiest?.cost == b.busiest?.cost && a.subscription == b.subscription && a.inProgress == b.inProgress
            && a.notes.map { $0.day + $0.text } == b.notes.map { $0.day + $0.text }
    }

    var activeDays: Int { days.filter { $0.cost > 0 }.count }

    /// `rs`: every record; only those of the month (and of the month before, for the change) are used.
    nonisolated static func make(_ rs: [UsageRecord], month: Date, cost: (UsageRecord) -> Double,
                                 aiName: (String) -> String, subscriptionPrice: Double = 0, notes: [String: String] = [:],
                                 now: Date = Date(), calendar cal: Calendar = .current) -> MonthPDFData? {
        guard let interval = cal.dateInterval(of: .month, for: month) else { return nil }
        let fmt = Forecast.formatter(cal)
        let key = String(fmt.string(from: interval.start).prefix(7))
        let used = rs.filter { $0.day.hasPrefix(key) }
        let total = used.reduce(0) { $0 + cost($1) }
        guard total > 0 else { return nil }

        var change: String?
        if let before = cal.date(byAdding: .month, value: -1, to: interval.start) {
            let prev = String(fmt.string(from: before).prefix(7))
            // A month half covered would look like a rise: compare only when its first day is known.
            if rs.contains(where: { $0.day <= fmt.string(from: before) }) {
                change = MonthReport.change(total, before: rs.filter { $0.day.hasPrefix(prev) }.reduce(0) { $0 + cost($1) })
            }
        }
        var byDay: [String: Double] = [:]
        for r in used { byDay[r.day, default: 0] += cost(r) }
        var days: [(Date, Double)] = []
        var d = interval.start
        while d < interval.end {
            days.append((d, byDay[fmt.string(from: d)] ?? 0))
            guard let next = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        let parts = { (b: [Breakdown], n: Int) in b.filter { $0.cost > 0 && !$0.name.isEmpty }.prefix(n).map { Part(key: $0.key, name: $0.name, cost: $0.cost) } }
        let ais = Store.breakdown(used, by: \.provider, cost: cost).map { var b = $0; b.name = aiName(b.key); return b }
        let claude = used.filter { $0.provider == "claude" }.reduce(0) { $0 + cost($1) }
        return MonthPDFData(
            month: interval.start, key: key, total: total, tokens: used.reduce(0) { $0 + $1.totalTokens }, change: change,
            days: days, ais: parts(ais, 6),
            projects: parts(Store.breakdown(used, by: \.projectKey, name: \.project, cost: cost), 6),
            models: parts(Store.breakdown(used, by: \.model, cost: cost).map { var b = $0; b.name = modelName(b.key); return b }, 6),
            busiest: days.max { $0.1 < $1.1 }.map { (date: $0.0, cost: $0.1) },
            subscription: subscriptionPrice > 0 && claude > 0 ? SubscriptionValue(price: subscriptionPrice, spent: claude) : nil,
            inProgress: interval.contains(now),
            notes: DayNotes.between(notes, from: fmt.string(from: interval.start), to: fmt.string(from: interval.end)))
    }
}

extension Store {
    func monthPDFData(_ month: Date) -> MonthPDFData? {
        MonthPDFData.make(records, month: month, cost: cost, aiName: providerName,
                          subscriptionPrice: hidden.providers.contains("claude") ? 0 : subscriptionPrice, notes: dayNotes)
    }

    /// The months a report can be made for: this one, then the last one.
    var reportMonths: [(title: String, month: Date)] {
        let cal = Calendar.current
        let now = Date()
        let last = cal.date(byAdding: .month, value: -1, to: now) ?? now
        let name = { (d: Date) in d.formatted(Date.FormatStyle(locale: Lang.locale).month(.wide).year()).capitalized }
        return [(tr("Mois dernier (\(name(last)))", "Last month (\(name(last)))"), last),
                (tr("Ce mois-ci (\(name(now)), en cours)", "This month (\(name(now)), in progress)"), now)]
    }

    /// Asks where to save the report of `month`, then writes it. False when nothing was saved.
    @discardableResult
    func exportMonthPDF(_ month: Date) -> Bool {
        guard let data = monthPDFData(month) else {
            let alert = NSAlert()
            alert.messageText = tr("Rien à mettre dans le rapport", "Nothing to put in the report")
            alert.informativeText = tr("Aucune dépense n'est connue pour ce mois.", "No spend is known for this month.")
            alert.runModal()
            return false
        }
        return save("ember-\(data.key).pdf", type: .pdf, failure: tr("Le rapport PDF n'a pas pu être enregistré", "The PDF report could not be saved")) { url in
            try MonthPDF.write(data, to: url)
        }
    }
}

enum MonthPDF {
    /// A4, in points.
    static let size = CGSize(width: 595, height: 842)

    struct Failed: LocalizedError {
        var errorDescription: String? { tr("Le fichier PDF n'a pas pu être créé.", "The PDF file could not be created.") }
    }

    @MainActor
    static func write(_ data: MonthPDFData, to url: URL) throws {
        try write(page: MonthPDFView(data: data), title: "Ember — " + data.key, to: url)
    }

    /// Draws one A4 page into a PDF file.
    @MainActor
    static func write<Page: View>(page: Page, title: String, to url: URL) throws {
        let renderer = ImageRenderer(content: page.frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .light))
        renderer.proposedSize = ProposedViewSize(size)
        var ok = false
        // A PDF is a file the user asked for: it keeps the real amounts, even in discreet mode.
        Discreet.plain { renderer.render { _, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle: title,
                                                                    kCGPDFContextCreator: "Ember"] as CFDictionary) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        } }
        if !ok { throw Failed() }
    }
}

/// The page itself: light, printable, numbers first.
struct MonthPDFView: View {
    let data: MonthPDFData

    var monthName: String { data.month.formatted(Date.FormatStyle(locale: Lang.locale).month(.wide).year()).capitalized }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "flame.fill").foregroundStyle(EmberTokens.Colors.accent)
                Text(tr("Rapport Ember", "Ember report")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(tr("Créé le ", "Made on ") + Date().formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Lang.locale)))
                    .font(.system(size: 9)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(monthName + (data.inProgress ? tr(" (en cours)", " (in progress)") : ""))
                    .font(.system(size: 24, weight: .bold))
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(money(data.total)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                    if let c = data.change {
                        Text(tr("\(c) vs mois d'avant", "\(c) vs month before")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                Text(tr("Dépense en équivalent API", "Spend at API-equivalent prices")).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                fact(tr("Tokens", "Tokens"), compact(data.tokens))
                fact(tr("Jours actifs", "Active days"), "\(data.activeDays)")
                fact(tr("Moyenne / jour actif", "Average / active day"), money(data.total / Double(max(data.activeDays, 1))))
                if let b = data.busiest {
                    fact(tr("Jour le plus chargé", "Busiest day"), b.date.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)) + " · " + money(b.cost))
                }
            }
            if let s = data.subscription {
                HStack(spacing: 8) {
                    Image(systemName: s.paysOff ? "checkmark.seal.fill" : "info.circle").foregroundStyle(s.paysOff ? EmberTokens.Colors.success : .secondary)
                    Text(s.paysOff ? tr("Abonnement Claude : \(money(s.spent)) d'usage pour \(money(s.price)), soit \(money(s.saved)) économisés.", "Claude subscription: \(money(s.spent)) of use for \(money(s.price)), so \(money(s.saved)) saved.")
                                   : tr("Abonnement Claude : \(money(s.spent)) d'usage pour \(money(s.price)).", "Claude subscription: \(money(s.spent)) of use for \(money(s.price))."))
                        .font(.system(size: 11))
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(EmberTokens.Colors.success.opacity(s.paysOff ? 0.08 : 0)).stroke(Color.black.opacity(0.08)))
            }
            VStack(alignment: .leading, spacing: 6) {
                heading(tr("Dépense par jour", "Spend per day"))
                Chart {
                    ForEach(data.days, id: \.date) { d in
                        BarMark(x: .value("Jour", d.date, unit: .day), y: .value("USD", d.cost))
                            .foregroundStyle(EmberTokens.Colors.accent).clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Lang.locale))
                    }
                }
                .chartYAxis {
                    AxisMarks { v in
                        AxisGridLine().foregroundStyle(Color.black.opacity(0.08))
                        AxisValueLabel { if let n = v.as(Double.self) { Text(money(n)) } }
                    }
                }
                .frame(height: 150)
            }
            HStack(alignment: .top, spacing: 24) {
                table(tr("Par IA", "By AI"), data.ais)
                table(tr("Par projet", "By project"), data.projects)
            }
            table(tr("Par modèle", "By model"), data.models)
            if !data.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    heading(tr("Notes", "Notes"))
                    ForEach(data.notes.prefix(8), id: \.day) { n in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(Day.date(n.day)?.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)) ?? n.day)
                                .foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                            Text(n.text).lineLimit(1)
                        }
                        .font(.system(size: 10))
                    }
                }
            }
            Spacer(minLength: 0)
            Text(tr("Montants calculés par Ember à partir des journaux de tes IA, aux prix publics de l'API. Ce n'est pas une facture.", "Amounts computed by Ember from your AIs' logs, at public API prices. This is not an invoice."))
                .font(.system(size: 8)).foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(width: MonthPDF.size.width, height: MonthPDF.size.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    func heading(_ t: String) -> some View { Text(t).font(.system(size: 12, weight: .semibold)) }

    func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func table(_ title: String, _ parts: [MonthPDFData.Part]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            heading(title)
            if parts.isEmpty {
                Text("—").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            ForEach(parts, id: \.key) { p in
                HStack(spacing: 8) {
                    Text(p.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(shareText(p.cost / data.total)).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    Text(money(p.cost)).monospacedDigit().frame(width: 64, alignment: .trailing)
                }
                .font(.system(size: 10))
                shareBar(p.cost / data.total, EmberTokens.Colors.accent).opacity(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Menu listing the months a PDF report can be made for.
struct MonthPDFMenu<Label: View>: View {
    @EnvironmentObject var store: Store
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu {
            ForEach(store.reportMonths, id: \.month) { m in
                Button(m.title) { store.exportMonthPDF(m.month) }
            }
            Divider()
            InvoiceMenu()
        } label: { label() }
    }
}
