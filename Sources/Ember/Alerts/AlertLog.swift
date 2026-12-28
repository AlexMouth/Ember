import SwiftUI

/// An alert macOS showed, kept to be read again later.
struct AlertLogEntry: Codable, Equatable, Identifiable {
    var at: Date
    var title: String
    var body: String
    /// Page of the dashboard the alert opens.
    var page: String = "overview"

    var id: String { "\(at.timeIntervalSince1970) \(title)" }
}

enum AlertLog {
    /// How many alerts are kept.
    static let keep = 200
    /// How many are shown before "Show all".
    static let shown = 8

    /// The list with a new alert on top, cut to the ones kept.
    static func adding(_ e: AlertLogEntry, to list: [AlertLogEntry]) -> [AlertLogEntry] {
        Array(([e] + list).prefix(keep))
    }

    /// Title without the "Ember — " every alert starts with.
    static func shortTitle(_ title: String) -> String {
        title.hasPrefix("Ember — ") ? String(title.dropFirst("Ember — ".count)) : title
    }
}

/// The alerts file, in Ember's support folder.
final class AlertLogDisk: Sendable {
    let url: URL

    init(url: URL) { self.url = url }

    func load() -> [AlertLogEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return (try? d.decode([AlertLogEntry].self, from: data)) ?? []
    }

    /// Returns false when the file could not be written.
    @discardableResult
    func save(_ list: [AlertLogEntry]) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        do { try e.encode(list).write(to: url, options: .atomic) } catch { return false }
        return true
    }
}

/// What Ember says when it cannot write one of its files.
enum SaveProblem {
    static var title: String { tr("Enregistrement impossible", "Can’t save") }
    static var alertLog: String {
        tr("Le journal des alertes n'a pas pu être enregistré : les dernières alertes seront perdues en quittant Ember. Vérifie l'espace libre du disque. Ember réessaiera à la prochaine alerte.",
           "The alert log could not be saved: the latest alerts will be lost when Ember quits. Check the free disk space. Ember will try again with the next alert.")
    }
    static var history: String {
        tr("L'historique (quotas et consommation) n'a pas pu être enregistré : les dernières mesures peuvent être perdues en quittant Ember. Vérifie l'espace libre du disque. Ember réessaiera tout seul.",
           "The history (quotas and usage) could not be saved: the latest readings may be lost when Ember quits. Check the free disk space. Ember will try again on its own.")
    }
}

extension Store {
    /// Keeps an alert that macOS showed.
    func logAlert(_ notice: Notice, at: Date = Date()) {
        alertLog = AlertLog.adding(AlertLogEntry(at: at, title: notice.title, body: notice.body, page: notice.page), to: alertLog)
        alertLogUnsaved = !alertLogDisk.save(alertLog)
    }

    func clearAlertLog() {
        alertLog = []
        alertLogUnsaved = !alertLogDisk.save([])
    }
}

/// The alerts received, newest first, in the alerts settings.
struct AlertLogList: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags

    var body: some View {
        let all = store.alertLog
        let list = flags.alertLogAll ? all : Array(all.prefix(AlertLog.shown))
        SettingsGroup(title: nil,
                      footer: tr("Les \(AlertLog.keep) dernières alertes reçues, gardées sur ce Mac seulement.", "The last \(AlertLog.keep) alerts received, kept on this Mac only."),
                      headless: all.isEmpty,
                      accessory: {
                          if !all.isEmpty {
                              Button(tr("Vider", "Clear")) { store.clearAlertLog(); flags.alertLogAll = false }
                                  .buttonStyle(.borderless).font(.caption)
                          }
                      }) {
            if all.isEmpty {
                SettingsRow(symbol: "tray", title: tr("Aucune alerte pour l'instant", "No alert yet"),
                            detail: tr("Chaque alerte reçue s'ajoutera ici, avec sa date.", "Each alert received will be added here, with its date."))
            }
            ForEach(list) { AlertLogRow(e: $0) }
            if all.count > AlertLog.shown {
                Button {
                    flags.alertLogAll.toggle()
                } label: {
                    Label(flags.alertLogAll ? tr("Afficher moins", "Show less") : tr("Tout afficher (\(all.count))", "Show all (\(all.count))"),
                          systemImage: flags.alertLogAll ? "chevron.up" : "chevron.down").font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless).padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
    }
}

struct AlertLogRow: View {
    let e: AlertLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(AlertLog.shortTitle(e.title)).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength: 8)
                Text(e.at.formatted(Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated).hour().minute()))
                    .font(.caption).foregroundStyle(EmberTokens.Colors.muted).monospacedDigit().fixedSize()
            }
            Text(e.body).font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}
