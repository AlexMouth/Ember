import AppKit
import SwiftUI

/// What one project, or one group of projects, cost over a month: a page to pass on to a client.
struct ProjectInvoiceData: Equatable {
    struct Line: Equatable { var date: Date; var messages: Int; var tokens: Int; var cost: Double }

    /// The project's or the group's name.
    var title: String
    /// For a group, the names of its projects.
    var projects: [String]
    var month: Date
    /// "yyyy-MM".
    var key: String
    var total: Double
    var tokens: Int
    var messages: Int
    /// The days with spend, in order.
    var days: [Line]
    var models: [MonthPDFData.Part]
    var inProgress: Bool

    nonisolated static func make(_ rs: [UsageRecord], title: String, projects: [String], month: Date,
                                 cost: (UsageRecord) -> Double, now: Date = Date(),
                                 calendar cal: Calendar = .current) -> ProjectInvoiceData? {
        guard let interval = cal.dateInterval(of: .month, for: month) else { return nil }
        let fmt = Forecast.formatter(cal)
        let key = String(fmt.string(from: interval.start).prefix(7))
        let used = rs.filter { $0.day.hasPrefix(key) }
        let total = used.reduce(0) { $0 + cost($1) }
        guard total > 0 else { return nil }
        let days = Dictionary(grouping: used, by: \.day).compactMap { day, g -> Line? in
            let c = g.reduce(0) { $0 + cost($1) }
            guard c > 0, let d = fmt.date(from: day) else { return nil }
            return Line(date: d, messages: g.reduce(0) { $0 + $1.messages }, tokens: g.reduce(0) { $0 + $1.totalTokens }, cost: c)
        }.sorted { $0.date < $1.date }
        let models = Store.breakdown(used, by: \.model, cost: cost).filter { $0.cost > 0 && !$0.name.isEmpty }
            .map { MonthPDFData.Part(key: $0.key, name: $0.name, cost: $0.cost) }
        return ProjectInvoiceData(title: title, projects: projects, month: interval.start, key: key, total: total,
                                  tokens: used.reduce(0) { $0 + $1.totalTokens }, messages: used.reduce(0) { $0 + $1.messages },
                                  days: days, models: Array(models.prefix(8)), inProgress: interval.contains(now))
    }
}

/// What an invoice covers.
enum InvoiceTarget: Hashable {
    case project(String)
    case group(String)
}

extension Store {
    func invoiceData(_ target: InvoiceTarget, month: Date) -> ProjectInvoiceData? {
        switch target {
        case .project(let key):
            return ProjectInvoiceData.make(records.filter { $0.projectKey == key }, title: projectName(key), projects: [],
                                           month: month, cost: cost)
        case .group(let name):
            let rs = ProjectGroups.records(records, group: name, groups: projectGroups)
            let keys = Set(rs.map(\.projectKey))
            return ProjectInvoiceData.make(rs, title: name, projects: keys.map(projectName).sorted(), month: month, cost: cost)
        }
    }

    /// Projects with spend over the last two months, the most expensive first.
    var invoiceProjects: [Breakdown] {
        let cal = Calendar.current
        let from = Day.string(cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: -1, to: Date()) ?? Date())?.start ?? Date())
        return Array(breakdown(records.filter { $0.day >= from }, by: \.projectKey, name: \.project)
            .filter { $0.cost > 0 && !$0.key.isEmpty }.prefix(20))
    }

    @discardableResult
    func exportInvoice(_ target: InvoiceTarget, month: Date) -> Bool {
        guard let data = invoiceData(target, month: month) else {
            let alert = NSAlert()
            alert.messageText = tr("Rien à facturer", "Nothing to invoice")
            alert.informativeText = tr("Aucune dépense n'est connue pour ce mois.", "No spend is known for this month.")
            alert.runModal()
            return false
        }
        let slug = data.title.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce("") { $0 + String($1) }
        return save("ember-\(slug)-\(data.key).pdf", type: .pdf, failure: tr("La facture PDF n'a pas pu être enregistrée", "The PDF invoice could not be saved")) { url in
            try MonthPDF.write(page: ProjectInvoiceView(data: data), title: "Ember — \(data.title) — \(data.key)", to: url)
        }
    }
}

/// The page: who, when, how much, then the detail by day and by model.
struct ProjectInvoiceView: View {
    let data: ProjectInvoiceData

    var monthName: String { data.month.formatted(Date.FormatStyle(locale: Lang.locale).month(.wide).year()).capitalized }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "flame.fill").foregroundStyle(EmberTokens.Colors.accent)
                Text(tr("Relevé Ember", "Ember statement")).font(.system(size: 13, weight: .semibold)).foregroundStyle(EmberTokens.Colors.muted)
                Spacer()
                Text(tr("Créé le ", "Made on ") + Date().formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Lang.locale)))
                    .font(.system(size: 9)).foregroundStyle(EmberTokens.Colors.muted)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(data.title).font(.system(size: 22, weight: .bold)).lineLimit(1).truncationMode(.middle)
                Text(monthName + (data.inProgress ? tr(" (en cours)", " (in progress)") : "")).font(.system(size: 13)).foregroundStyle(EmberTokens.Colors.muted)
                if !data.projects.isEmpty {
                    Text(tr("Projets : ", "Projects: ") + data.projects.joined(separator: ", "))
                        .font(.system(size: 9)).foregroundStyle(EmberTokens.Colors.muted).lineLimit(2)
                }
            }
            HStack(spacing: 0) {
                fact(tr("Total", "Total"), money(data.total), big: true)
                fact(tr("Jours facturés", "Days billed"), "\(data.days.count)")
                fact(tr("Messages", "Messages"), data.messages.formatted(.number.locale(Lang.locale)))
                fact("Tokens", compact(data.tokens))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("Détail par jour", "Detail by day")).font(.system(size: 12, weight: .semibold)).padding(.bottom, 6)
                row(tr("Jour", "Day"), tr("Messages", "Messages"), "Tokens", tr("Montant", "Amount"), header: true)
                ForEach(Array(data.days.enumerated()), id: \.offset) { i, d in
                    row(d.date.formatted(Date.FormatStyle(locale: Lang.locale).weekday(.abbreviated).day().month(.abbreviated)),
                        d.messages.formatted(.number.locale(Lang.locale)), compact(d.tokens), money(d.cost))
                        .background(i % 2 == 1 ? Color.black.opacity(0.03) : .clear)
                }
                row(tr("Total", "Total"), data.messages.formatted(.number.locale(Lang.locale)), compact(data.tokens), money(data.total), header: true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Par modèle", "By model")).font(.system(size: 12, weight: .semibold))
                ForEach(data.models, id: \.key) { p in
                    HStack(spacing: 8) {
                        Text(modelName(p.name)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(shareText(p.cost / data.total)).foregroundStyle(EmberTokens.Colors.muted).frame(width: 40, alignment: .trailing)
                        Text(money(p.cost)).monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                    .font(.system(size: 10))
                }
            }
            Spacer(minLength: 0)
            Text(tr("Montants calculés par Ember à partir des journaux des IA, aux prix publics de l'API (équivalent API). Document indicatif, pas une facture officielle.", "Amounts computed by Ember from the AIs' logs, at public API prices (API equivalent). An indicative statement, not an official invoice."))
                .font(.system(size: 8)).foregroundStyle(EmberTokens.Colors.muted)
        }
        .padding(40)
        .frame(width: MonthPDF.size.width, height: MonthPDF.size.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
    }

    func fact(_ title: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9)).foregroundStyle(EmberTokens.Colors.muted)
            Text(value).font(.system(size: big ? 20 : 13, weight: .semibold)).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func row(_ a: String, _ b: String, _ c: String, _ d: String, header: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(width: 70, alignment: .trailing)
            Text(c).frame(width: 70, alignment: .trailing)
            Text(d).frame(width: 80, alignment: .trailing)
        }
        .font(.system(size: data.days.count > 24 ? 8.5 : 9.5, weight: header ? .semibold : .regular)).monospacedDigit()
        .padding(.vertical, data.days.count > 24 ? 1.5 : 2.5).padding(.horizontal, 4)
        .overlay(alignment: .bottom) { if header { Rectangle().fill(Color.black.opacity(0.15)).frame(height: 0.5) } }
    }
}

/// Menu to make the invoice of a group or of a project, for last month or this month.
struct InvoiceMenu: View {
    @EnvironmentObject var store: Store

    var body: some View {
        Menu(tr("Relevé d'un projet ou d'un groupe", "Statement for a project or group")) {
            let groups = store.groupNames
            if !groups.isEmpty {
                Section(tr("Groupes", "Groups")) {
                    ForEach(groups, id: \.self) { g in months(g, .group(g)) }
                }
            }
            Section(tr("Projets", "Projects")) {
                ForEach(store.invoiceProjects, id: \.key) { p in months(p.name, .project(p.key)) }
            }
        }
    }

    func months(_ title: String, _ target: InvoiceTarget) -> some View {
        Menu(title) {
            ForEach(store.reportMonths, id: \.month) { m in
                Button(m.title) { store.exportInvoice(target, month: m.month) }
            }
        }
    }
}
