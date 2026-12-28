import SwiftUI

struct GeneralPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var login: LoginState
    @ObservedObject private var hotKey = HotKey.shared
    @StateObject private var lang = LanguageState()

    var body: some View {
        SettingsGroup(tr("Démarrage", "Startup")) {
            SettingsRow(symbol: "power", title: tr("Ouvrir Ember à l'ouverture de session", "Open Ember at login"),
                        detail: tr("Ember se lance discrètement dans la barre des menus, sans fenêtre.", "Ember starts quietly in the menu bar, with no window.")) {
                Toggle(tr("Ouvrir Ember à l'ouverture de session", "Open Ember at login"), isOn: $login.enabled).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "dock.rectangle", title: tr("Afficher Ember dans le Dock", "Show Ember in the Dock"),
                        detail: tr("Un clic sur l'icône ouvre le tableau de bord. La flamme reste dans la barre des menus.", "Click the icon to open the dashboard. The flame stays in the menu bar.")) {
                Toggle(tr("Afficher Ember dans le Dock", "Show Ember in the Dock"), isOn: store.$dockIcon).labelsHidden().toggleStyle(.switch)
            }
            if store.dockIcon {
                SettingsRow(symbol: "app.badge", title: tr("Chiffre sur l'icône du Dock", "Number on the Dock icon"),
                            detail: tr("Le quota est celui de l'IA suivie dans la barre des menus.", "The quota is that of the AI tracked in the menu bar.")) {
                    Picker(tr("Chiffre sur l'icône du Dock", "Number on the Dock icon"), selection: store.$dockBadge) {
                        ForEach(DockBadge.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        SettingsGroup(tr("Langue", "Language"), footer: tr("« Langue du Mac » suit la langue de ton Mac, en français ou en anglais.", "“Mac language” follows your Mac's language, English or French.")) {
            SettingsRow(symbol: "globe", title: tr("Langue d'Ember", "Ember's language"),
                        detail: lang.choice == Lang.launchChoice ? tr("Pour Ember seulement.", "For Ember only.")
                            : tr("La nouvelle langue s'applique après avoir relancé Ember.", "The new language applies once Ember restarts.")) {
                HStack {
                    if lang.choice != Lang.launchChoice, Bundle.main.bundleIdentifier != nil {
                        Button(tr("Relancer Ember", "Restart Ember")) { Lang.relaunch() }
                    }
                    Picker(tr("Langue d'Ember", "Ember's language"), selection: $lang.choice) {
                        ForEach(Lang.Choice.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        CurrencySettings()
        SettingsGroup(tr("Raccourci clavier", "Keyboard shortcut"), footer: tr("Ouvre ou ferme le menu d'Ember depuis n'importe quelle app. Dans la fenêtre, ⌘1 à ⌘9 changent de page, dans l'ordre de la barre latérale, et ⌘K cherche partout.", "Opens or closes Ember’s menu from any app. In the window, ⌘1 to ⌘9 change page, in sidebar order, and ⌘K searches everywhere.")) {
            SettingsRow(symbol: "keyboard", title: tr("Raccourci", "Shortcut"),
                        detail: tr("Choisis-en un que tes autres apps n'utilisent pas.", "Pick one your other apps don’t use.")) {
                Picker(tr("Raccourci", "Shortcut"), selection: Binding { hotKey.choice } set: { hotKey.choose($0) }) {
                    ForEach(HotKey.Choice.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if let problem = hotKey.problem {
                WarningText(problem).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        SettingsGroup(tr("Actualisation", "Refresh"), footer: tr("Ember s'actualise dès qu'une de tes IA écrit (au plus toutes les 30 s) et à chaque ouverture du menu (au plus une fois par minute).", "Ember refreshes as soon as one of your AIs writes (at most every 30 s) and each time you open the menu (at most once a minute).")) {
            SettingsRow(symbol: "arrow.clockwise", title: tr("Vérification régulière", "Regular check"),
                        detail: tr("Relit le quota Claude, et tes journaux au cas où un changement aurait échappé.", "Reads the Claude quota again, and your logs in case a change was missed.")) {
                Picker(tr("Vérification régulière", "Regular check"), selection: store.$refreshMinutes) {
                    ForEach([1, 2, 5, 10, 15, 30], id: \.self) { Text(tr("Toutes les \($0) min", "Every \($0) min")).tag($0) }
                }
                .labelsHidden().fixedSize()
                .onChange(of: store.refreshMinutes) { _, _ in store.schedule() }
            }
            ActivityReader(store) { a in
                SettingsRow(symbol: "clock", title: tr("Dernière actualisation", "Last refresh"),
                            detail: a.lastRefresh.map { $0.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale)).capitalizedFirst } ?? tr("Jamais", "Never")) {
                    if a.refreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(tr("Actualiser maintenant", "Refresh now")) { store.refresh() }
                    }
                }
            }
        }
        .advancedOnly()
    }
}

/// The language picked, written for the next launch as soon as it changes.
final class LanguageState: ObservableObject {
    @Published var choice = Lang.choice { didSet { Lang.choice = choice } }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
