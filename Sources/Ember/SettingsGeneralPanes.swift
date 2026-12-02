import AppKit
import SwiftUI

// MARK: - Général

struct GeneralPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var login: LoginState
    @ObservedObject private var hotKey = HotKey.shared

    var body: some View {
        SettingsGroup("Démarrage") {
            SettingsRow(symbol: "power", title: "Ouvrir Ember à l'ouverture de session",
                        detail: "Ember se lance discrètement dans la barre des menus, sans fenêtre.") {
                Toggle("Ouvrir Ember à l'ouverture de session", isOn: $login.enabled).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup("Actualisation", footer: "Ember actualise aussi à chaque ouverture du menu (au plus une fois par minute).") {
            SettingsRow(symbol: "arrow.clockwise", title: "Fréquence",
                        detail: "Relit les journaux de tes IA et le quota Claude.") {
                Picker("Fréquence", selection: store.$refreshMinutes) {
                    ForEach([1, 2, 5, 10, 15, 30], id: \.self) { Text("Toutes les \($0) min").tag($0) }
                }
                .labelsHidden().fixedSize()
                .onChange(of: store.refreshMinutes) { _, _ in store.schedule() }
            }
            SettingsRow(symbol: "clock", title: "Dernière actualisation",
                        detail: store.lastRefresh.map { $0.formatted(.relative(presentation: .named)).capitalizedFirst } ?? "Jamais") {
                if store.refreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Actualiser maintenant") { store.refresh() }
                }
            }
        }
        SettingsGroup("Raccourci clavier", footer: "Ouvre ou ferme le menu d'Ember depuis n'importe quelle app.") {
            SettingsRow(symbol: "keyboard", title: "Raccourci",
                        detail: "Choisis-en un que tes autres apps n'utilisent pas.") {
                Picker("Raccourci", selection: Binding { hotKey.choice } set: { hotKey.choose($0) }) {
                    ForEach(HotKey.Choice.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            if let problem = hotKey.problem {
                WarningText(problem).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        SettingsGroup("Tableau de bord", footer: "Le style s'applique au graphique « Dépense » de l'aperçu et des pages par agent.") {
            SpendStylePicker()
        }
    }
}

/// Four tiles, one per spend-chart style.
struct SpendStylePicker: View {
    @AppStorage("spendStyle") private var styleRaw = SpendStyle.stacked.rawValue

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(SpendStyle.allCases) { s in
                let on = styleRaw == s.rawValue
                Button { styleRaw = s.rawValue } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: s.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(on ? Color.white : Color.orange)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.orange : Color.orange.opacity(0.14)))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.label).font(.callout.weight(.semibold))
                            Text(s.detail).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(on ? Color.orange : Color.secondary.opacity(0.5))
                            .accessibilityHidden(true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.orange.opacity(0.08) : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(on ? Color.orange.opacity(0.6) : Color.primary.opacity(0.1), lineWidth: on ? 1.5 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(10)
    }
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
        SettingsGroup("Contenu") {
            SettingsRow(symbol: "textformat", title: "Texte affiché") {
                Picker("Texte affiché", selection: store.$menuMode) {
                    Text("Quota restant, sinon dépense").tag("auto")
                    Text("Quota restant").tag("quota")
                    Text("Dépense du jour").tag("cost")
                    Text("Aucun (flamme seule)").tag("icon")
                }
                .labelsHidden().fixedSize()
            }
            if store.menuMode == "auto" || store.menuMode == "quota" {
                SettingsRow(symbol: "gauge.with.dots.needle.50percent", title: "Quota suivi",
                            detail: "La fenêtre la plus proche de sa limite (5 h, 7 j…). Elle règle aussi la couleur et la jauge. Un « ? » signale un relevé ancien.") {
                    Picker("Quota suivi", selection: store.$menuProvider) {
                        ForEach(quotaProviders) { p in
                            Text(p.name + (store.hidden.providers.contains(p.id) ? " (masquée)" : "")).tag(p.id)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        SettingsGroup("Apparence") {
            SettingsRow(symbol: "flame.fill", tint: .green, title: "Flamme colorée selon le quota",
                        detail: "Verte tant que tout va bien, orange dès 80 % utilisés, rouge dès 95 %.") {
                Toggle("Flamme colorée selon le quota", isOn: store.$menuTint).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "chart.bar.fill", title: "Mini-jauge du quota restant",
                        detail: "Petite barre verticale à droite de la flamme.") {
                Toggle("Mini-jauge du quota restant", isOn: store.$menuGauge).labelsHidden().toggleStyle(.switch)
            }
        }
    }
}

/// Live preview of the menu-bar item, drawn in a fake menu bar.
struct MenuBarPreview: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let state = store.menuBar
        let t = state.text
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Spacer()
                HStack(spacing: 4) {
                    if let img = AppDelegate.flame(level: state.level, remaining: state.gauge, dimmed: state.dimmed) {
                        Image(nsImage: img).renderingMode(state.level == nil ? .template : .original)
                    }
                    if !t.isEmpty { Text(t).monospacedDigit() }
                }
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(Date().formatted(.dateTime.weekday(.abbreviated).hour().minute()))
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
            Text("Aperçu en direct").font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).padding(10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aperçu de la barre des menus : \(t.isEmpty ? "flamme seule" : t)")
    }
}
