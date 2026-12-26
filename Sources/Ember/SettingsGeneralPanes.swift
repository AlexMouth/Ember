import AppKit
import SwiftUI

// MARK: - Général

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
            SettingsRow(symbol: "clock", title: tr("Dernière actualisation", "Last refresh"),
                        detail: store.lastRefresh.map { $0.formatted(Date.RelativeFormatStyle(presentation: .named, locale: Lang.locale)).capitalizedFirst } ?? tr("Jamais", "Never")) {
                if store.refreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Button(tr("Actualiser maintenant", "Refresh now")) { store.refresh() }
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

// MARK: - Barre des menus

struct MenuBarPane: View {
    @EnvironmentObject var store: Store

    var quotaProviders: [ProviderInfo] {
        let ids = Set(store.quotas.map(\.provider)).union(["claude", "codex"]).subtracting(store.hidden.providers)
        // The one chosen stays in the list even hidden, else the picker would look empty.
        return store.all.providers.filter { ids.contains($0.id) || $0.id == store.menuProvider }
    }

    var body: some View {
        MenuBarPreview()
        SettingsGroup(tr("À côté de la flamme", "Next to the flame")) {
            SettingsRow(symbol: "textformat", title: tr("Texte affiché", "Text shown")) {
                Picker(tr("Texte affiché", "Text shown"), selection: store.$menuMode) {
                    Text(tr("Quota restant, sinon dépense", "Quota left, else spend")).tag("auto")
                    Text(tr("Quota restant", "Quota left")).tag("quota")
                    Text(tr("Dépense du jour", "Today’s spend")).tag("cost")
                    Text(tr("Aucun (flamme seule)", "None (flame only)")).tag("icon")
                }
                .labelsHidden().fixedSize()
            }
            if store.menuMode == "auto" || store.menuMode == "quota" {
                SettingsRow(symbol: "gauge.with.dots.needle.50percent", title: tr("Quota suivi", "Tracked quota"),
                            detail: tr("La fenêtre la plus proche de sa limite (5 h, 7 j…). Elle règle aussi la couleur et la jauge. Un « ? » signale un relevé ancien.", "The window closest to its limit (5h, 7d…). It also sets the color and the gauge. A “?” marks an old reading.")) {
                    Picker(tr("Quota suivi", "Tracked quota"), selection: store.$menuProvider) {
                        ForEach(quotaProviders) { p in
                            Text(p.name + (store.hidden.providers.contains(p.id) ? tr(" (masquée)", " (hidden)") : "")).tag(p.id)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        SettingsGroup(tr("Apparence", "Appearance")) {
            SettingsRow(symbol: "flame", tint: .orange, title: tr("Flamme vivante", "Living flame"),
                        detail: tr("La flamme grandit avec la dépense du jour, comparée à une journée habituelle : braises tant que rien n'est dépensé, petite un jour calme, grande un jour chargé. Orange dès 1,5 fois une journée habituelle, rouge dès 3 fois.",
                                   "The flame grows with today's spend, next to a usual day: embers while nothing is spent, small on a calm day, big on a busy one. Orange from 1.5 times a usual day, red from 3 times.")) {
                Toggle(tr("Flamme vivante", "Living flame"), isOn: store.$menuLive).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "flame.fill", tint: .green, title: tr("Flamme colorée selon le quota", "Flame colored by quota"),
                        detail: tr("Verte tant que tout va bien, orange dès 80 % utilisés, rouge dès 95 %.", "Green while all is well, orange from 80% used, red from 95%.")) {
                Toggle(tr("Flamme colorée selon le quota", "Flame colored by quota"), isOn: store.$menuTint).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "chart.bar.fill", title: tr("Mini-jauge du quota restant", "Mini gauge of quota left"),
                        detail: tr("Petite barre verticale à droite de la flamme.", "Small vertical bar to the right of the flame.")) {
                Toggle(tr("Mini-jauge du quota restant", "Mini gauge of quota left"), isOn: store.$menuGauge).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup(tr("Contenu du menu", "Menu content"),
                      footer: tr("Ce qui s'affiche quand tu cliques sur la flamme. Le tableau de bord montre toujours tout.", "What shows when you click the flame. The dashboard always shows everything.")) {
            popRow("gauge.with.dots.needle.50percent", tr("Quotas", "Quotas"), tr("L'IA la plus proche de sa limite en grand, les autres en une ligne.", "The AI closest to its limit in large, the others on one line."), store.$popQuotas)
            popRow("bubble.left.and.bubble.right", tr("Sessions en cours", "Current sessions"), tr("Toutes les conversations actives, de toutes les IA.", "Every active conversation, from every AI."), store.$popSessions)
            popRow("dollarsign.circle", tr("Dépense", "Spend"), tr("Aujourd'hui, 30 jours et tokens.", "Today, 30 days and tokens."), store.$popSpend)
            popRow("chart.bar.xaxis", tr("Graphique 7 jours", "7-day chart"), tr("Avec la ligne d'une journée habituelle.", "With the line of a usual day."), store.$popWeek)
            popRow("person.3", tr("Répartition par IA", "Split by AI"), tr("Ce que chaque IA a coûté sur 30 jours.", "What each AI cost over 30 days."), store.$popAgents)
        }
    }
}

extension MenuBarPane {
    func popRow(_ symbol: String, _ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        SettingsRow(symbol: symbol, title: title, detail: detail) {
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// Live preview of the menu-bar item, drawn in a fake menu bar.
struct MenuBarPreview: View {
    /// Shown instead of the real item.
    var example: MenuBarState?
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let state = example ?? store.menuBar
        let t = state.text
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Spacer()
                HStack(spacing: 4) {
                    if let img = AppDelegate.flame(level: state.level, remaining: state.gauge, dimmed: state.dimmed, heat: state.heat) {
                        Image(nsImage: img).renderingMode(state.level == nil ? .template : .original)
                    }
                    if !t.isEmpty { Text(t).monospacedDigit() }
                }
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(Date().formatted(Date.FormatStyle(locale: Lang.locale).weekday(.abbreviated).hour().minute()))
            }
            .font(.system(size: 13))
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(.ultraThinMaterial)
            Spacer(minLength: 0)
        }
        .frame(height: 92)
        .background(
            LinearGradient(colors: scheme == .dark ? [Color(red: 0.16, green: 0.2, blue: 0.36), Color(red: 0.36, green: 0.18, blue: 0.3)]
                                                   : [Color(red: 0.62, green: 0.75, blue: 0.95), Color(red: 0.95, green: 0.74, blue: 0.68)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .overlay(alignment: .bottomLeading) {
            Text(example == nil ? tr("Aperçu en direct", "Live preview") : tr("Exemple", "Example")).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).padding(10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Aperçu de la barre des menus : \(t.isEmpty ? "flamme seule" : t)", "Menu bar preview: \(t.isEmpty ? "flame only" : t)"))
    }
}
