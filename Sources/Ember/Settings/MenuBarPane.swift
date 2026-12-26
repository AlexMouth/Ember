import SwiftUI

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
                    if let img = FlameIcon.image(level: state.level, remaining: state.gauge, dimmed: state.dimmed, heat: state.heat) {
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
