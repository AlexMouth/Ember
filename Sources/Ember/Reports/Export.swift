import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What to put in the CSV file. Starts from what the window shows.
@MainActor
final class ExportOptions: ObservableObject, Identifiable {
    @Published var period: Period
    @Published var provider: String?
    @Published var model: String?
    @Published var project: String?  // projectKey

    init(period: Period = Period(), provider: String? = nil, model: String? = nil, project: String? = nil) {
        (self.period, self.provider, self.model, self.project) = (period, provider, model, project)
    }

    var filter: UsageFilter { period.filter(provider: provider, model: model, project: project) }
}

struct ExportSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject var options: ExportOptions
    let close: () -> Void

    var body: some View {
        let rows = store.filtered(options.filter)
        let projects = Dictionary(store.records.map { ($0.projectKey, $0.project) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Exporter en CSV", "Export to CSV")).font(.ember(22))
                Text(tr("Une ligne par jour, agent, modèle et projet, avec les tokens et le coût. Le chemin des projets n'est pas exporté.", "One row per day, agent, model and project, with tokens and cost. Project paths aren't exported."))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
            }
            Form {
                Picker(tr("Période", "Period"), selection: $options.period.range) {
                    ForEach(Range.allCases) { Text($0.title).tag($0) }
                }
                if options.period.range == .custom {
                    LabeledContent(tr("Dates", "Dates")) { PeriodDates(period: $options.period) }
                }
                choice(tr("Agent", "Agent"), all: tr("Tous", "All"), $options.provider, values(\.provider), store.providerName)
                choice(tr("Modèle", "Model"), all: tr("Tous", "All"), $options.model, values(\.model), modelName)
                choice(tr("Projet", "Project"), all: tr("Tous", "All"), $options.project, values(\.projectKey), { projects[$0] ?? store.projectName($0) })
            }
            Text(tr("Pour Codex, la colonne « messages » compte les relevés d'usage, pas les messages.", "For Codex, the “messages” column counts usage records, not messages."))
                .font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(rows.isEmpty ? tr("Aucun usage pour ces choix.", "No usage for these choices.")
                     : tr("\(rows.count) ligne\(rows.count > 1 ? "s" : "") · \(money(store.totalCost(rows)))", "\(rows.count) row\(rows.count > 1 ? "s" : "") · \(money(store.totalCost(rows)))"))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted).monospacedDigit()
                Spacer()
                Button(tr("Annuler", "Cancel"), role: .cancel, action: close).emberSoft().keyboardShortcut(.cancelAction)
                Button(tr("Exporter…", "Export…")) { if store.export(rows) { close() } }.emberProminent()
                    .keyboardShortcut(.defaultAction).disabled(rows.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    private func values(_ key: KeyPath<UsageRecord, String>) -> [String] {
        Array(Set(store.records.map { $0[keyPath: key] })).filter { !$0.isEmpty }
    }

    /// The current choice is always listed, so that it stays visible even without any usage left.
    private func choice(_ title: String, all: String, _ selection: Binding<String?>, _ values: [String],
                        _ name: @escaping (String) -> String) -> some View {
        let named = Set(values).union([selection.wrappedValue].compactMap { $0 }).map { (id: $0, name: name($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return Picker(title, selection: selection) {
            Text(all).tag(String?.none)
            Divider()
            ForEach(named, id: \.id) { Text($0.name).lineLimit(1).tag(String?.some($0.id)) }
        }
    }
}

extension Store {
    /// The folder of a project is never written, only its name.
    func csv(_ rows: [UsageRecord]) -> String {
        var s = Store.csvRow(["day", "provider", "model", "project", "input", "output", "cache_read", "cache_write",
                              "messages", "cost_usd", "estimated"])
        for r in rows.sorted(by: { $0.day < $1.day }) {
            s += Store.csvRow([r.day, r.provider, r.model, r.project, String(r.input), String(r.output),
                               String(r.cacheRead), String(r.cacheWrite), String(r.messages),
                               String(format: "%.4f", cost(r)), String(r.estimated)])
        }
        return s
    }

    /// One line per session, in the order given. Times are local, as in the window; the folder is never written.
    nonisolated static func sessionsCSV(_ list: [SessionInfo], timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var s = csvRow(["session", "start", "last_message", "project", "model", "messages", "tokens",
                        "active_minutes", "cost_usd"])
        for x in list {
            s += csvRow([x.id, f.string(from: x.start), f.string(from: x.last), x.project, x.model, String(x.messages),
                         String(x.tokens), String(format: "%.1f", x.active / 60), String(format: "%.4f", x.cost)])
        }
        return s
    }

    func writeCSV(_ rows: [UsageRecord], to url: URL) throws {
        try csv(rows).write(to: url, atomically: true, encoding: .utf8)
    }

    @discardableResult
    func export(_ rows: [UsageRecord]) -> Bool {
        save("ember-\(Day.string(Date())).csv") { try writeCSV(rows, to: $0) }
    }

    @discardableResult
    func exportSessions(_ list: [SessionInfo]) -> Bool {
        let text = Store.sessionsCSV(list)
        return save("ember-sessions-\(Day.string(Date())).csv") { try text.write(to: $0, atomically: true, encoding: .utf8) }
    }

    /// Asks where to save the file, then shows it in the Finder or says why it could not be written.
    /// False when nothing was saved.
    func save(_ name: String, type: UTType = .commaSeparatedText, failure: String = tr("L'export CSV a échoué", "The CSV export failed"),
              _ write: (URL) throws -> Void) -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try write(url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return true
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = failure
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }
}
