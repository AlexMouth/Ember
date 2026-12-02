import AppKit
import SwiftUI

// MARK: - Pages

final class SettingsFlags: ObservableObject {
    /// `--settings-confirm-reset` opens the reset sheet at launch (used for screenshots).
    @Published var confirmReset = CommandLine.arguments.contains("--settings-confirm-reset")
    /// `--settings-bottom` scrolls the page to its end at launch (used for screenshots).
    let startAtBottom = CommandLine.arguments.contains("--settings-bottom")
    /// Word typed in the reset sheet; the Erase button stays disabled until it matches.
    @Published var resetTyped = ""
    /// Result of the last reset, shown under the Danger zone (nil = nothing done yet).
    @Published var resetDone: Bool? = nil
    @Published var export: ExportOptions?
    @Published var pricesAllTime = false
    @Published var pricesReloaded = false
    @Published var noticeTesting = false
    @Published var noticeTested = false
    /// `--settings-pane <name>` opens a given pane (used for screenshots).
    @Published var pane: SettingsPage? = CommandLine.arguments.firstIndex(of: "--settings-pane")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? SettingsPage(rawValue: CommandLine.arguments[$0 + 1]) : nil } ?? .general
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, menuBar, alerts, claude, data, sources, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: "Général"
        case .menuBar: "Barre des menus"
        case .alerts: "Notifications"
        case .claude: "Compte Claude"
        case .data: "Données et prix"
        case .sources: "Sources"
        case .about: "À propos"
        }
    }
    var subtitle: String {
        switch self {
        case .general: "Démarrage et fréquence d'actualisation."
        case .menuBar: "Ce qu'Ember affiche à côté de la flamme."
        case .alerts: "Budgets mensuels et seuils de quota."
        case .claude: "Lecture du quota réel de ton abonnement Claude."
        case .data: "Prix appliqués à chaque modèle, export et historique."
        case .sources: "Les IA détectées, les fichiers lus et ce qu'Ember affiche."
        case .about: "Version, mises à jour et confidentialité."
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .menuBar: "menubar.rectangle"
        case .alerts: "bell.badge.fill"
        case .claude: "key.fill"
        case .data: "dollarsign.circle.fill"
        case .sources: "square.stack.3d.up.fill"
        case .about: "info.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .general: .gray
        case .menuBar: .blue
        case .alerts: .red
        case .claude: .orange
        case .data: .green
        case .sources: .indigo
        case .about: .gray
        }
    }
}

/// System Settings–style icon: white glyph on a rounded colour tile.
struct SettingsIcon: View {
    let page: SettingsPage
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Building blocks

/// Rounded group of rows separated by hairlines, with an optional title and footnote.
struct SettingsGroup<Content: View, Accessory: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                    Spacer()
                    accessory
                }
                .padding(.horizontal, 4)
            }
            _VariadicView.Tree(Divided()) { content }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    struct Divided: _VariadicView_UnaryViewRoot {
        @MainActor func body(children: _VariadicView.Children) -> some View {
            let last = children.last?.id
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child
                    if child.id != last { Divider().padding(.leading, 14) }
                }
            }
        }
    }
}

extension SettingsGroup where Accessory == EmptyView {
    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, footer: footer, accessory: { EmptyView() }, content: content)
    }
}

/// One line of a group: optional symbol, title, explanation underneath, control on the right.
struct SettingsRow<Control: View>: View {
    var symbol: String? = nil
    var tint: Color = .secondary
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint).frame(width: 20)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(minHeight: 44)
    }
}

extension SettingsRow where Control == EmptyView {
    init(symbol: String? = nil, tint: Color = .secondary, title: String, detail: String? = nil) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail) { EmptyView() }
    }
}

/// Real sidebar material (follows the desktop and the window's active state).
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

// MARK: - Window

/// Settings window: sidebar of panes and a scrolling page with a header, like System Settings.
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @StateObject private var login = LoginState()
    @ObservedObject var flags: SettingsFlags

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 220)
            Divider()
            let p = flags.pane ?? .general
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header(p)
                        page(p)
                        Color.clear.frame(height: 0).id("bottom")
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
                .onAppear {
                    if flags.startAtBottom {
                        for t in [1.5, 3.5, 6.0] {  // the model table fills in late
                            DispatchQueue.main.asyncAfter(deadline: .now() + t) { proxy.scrollTo("bottom", anchor: .bottom) }
                        }
                    }
                }
            }
            .id(p)  // back to the top when switching panes
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        .frame(minWidth: 780, idealWidth: 880, minHeight: 540, idealHeight: 640)
        .sheet(isPresented: $flags.confirmReset, onDismiss: { flags.resetTyped = "" }) {
            ResetConfirmSheet(flags: flags).environmentObject(store)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Ember").font(.headline)
                    Text("Version \(Updater.shared.current)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18).padding(.top, 44).padding(.bottom, 10)
            List(SettingsPage.allCases, selection: $flags.pane) { p in
                Label { Text(p.title) } icon: { SettingsIcon(page: p) }
                    .padding(.vertical, 2)
                    .tag(p)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .background(SidebarMaterial().ignoresSafeArea())
    }

    private func header(_ p: SettingsPage) -> some View {
        HStack(spacing: 14) {
            SettingsIcon(page: p, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).font(.title2.weight(.bold))
                Text(p.subtitle).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func page(_ p: SettingsPage) -> some View {
        switch p {
        case .general: GeneralPane(login: login)
        case .menuBar: MenuBarPane()
        case .alerts: AlertsPane(flags: flags)
        case .claude: ClaudePane()
        case .data: DataPane(flags: flags)
        case .sources: SourcesPane()
        case .about: AboutPane()
        }
    }
}

// MARK: - Général

private struct GeneralPane: View {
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
private struct SpendStylePicker: View {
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

private struct MenuBarPane: View {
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

// MARK: - Notifications

private struct AlertsPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags

    var forecastRange: String {
        let f = store.monthForecast
        return f.hasRange ? " (probablement entre \(money(f.low)) et \(money(f.high)))" : ""
    }

    var body: some View {
        let budget = store.monthlyBudget
        let spent = store.monthCost
        SettingsGroup("Budget mensuel", footer: "Notification à 80 % puis à 100 % du budget. Le dépassement prévu est signalé une fois par mois, à partir du 5. Laisse 0 pour désactiver ces alertes.") {
            SettingsRow(symbol: "dollarsign.circle", title: "Budget", detail: "En équivalent API (USD).") {
                TextField("Aucun", value: store.$monthlyBudget, format: .currency(code: "USD").precision(.fractionLength(0)))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Budget mensuel")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Ce mois-ci").foregroundStyle(.secondary)
                    Spacer()
                    Text(money(spent)).font(.title3.weight(.semibold)).monospacedDigit()
                    if budget > 0 { Text("sur \(money(budget))").foregroundStyle(.secondary) }
                }
                if budget > 0 {
                    let f = min(spent / budget, 1)
                    ProgressView(value: f).tint(f >= 1 ? .red : f >= 0.8 ? .orange : .green)
                }
                Text("Projection en fin de mois : \(money(store.monthProjection))" + forecastRange).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            SettingsRow(symbol: "chart.line.uptrend.xyaxis", title: "Prévenir si le budget risque d'être dépassé") {
                Toggle("Prévenir si le budget risque d'être dépassé", isOn: store.$budgetForecast).labelsHidden().toggleStyle(.switch)
            }
            .disabled(budget <= 0)
        }
        ProjectBudgetsGroup()
        SettingsGroup("Quotas d'abonnement", footer: "Chaque alerte est envoyée une seule fois par fenêtre (5 h, hebdomadaire…). L'épuisement prévu tient compte du rythme depuis le début de la fenêtre : une courte période intense peut le déclencher.") {
            SettingsRow(symbol: "exclamationmark.triangle", title: "Prévenir quand il reste") {
                Picker("Prévenir quand il reste", selection: store.$quotaAlert) {
                    Text("Jamais").tag(0)
                    ForEach([30, 20, 10, 5], id: \.self) { Text("\($0) %").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            SettingsRow(symbol: "xmark.octagon", title: "Prévenir quand la limite est atteinte") {
                Toggle("Prévenir quand la limite est atteinte", isOn: store.$quotaAlertFull).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "chart.line.downtrend.xyaxis", title: "Prévenir si le quota risque de s'épuiser",
                        detail: "Si, à ce rythme, il ne tient pas jusqu'à sa réinitialisation.") {
                Toggle("Prévenir si le quota risque de s'épuiser", isOn: store.$quotaAlertRunOut).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "arrow.counterclockwise", title: "Prévenir quand le quota est de nouveau disponible",
                        detail: "Après avoir atteint sa limite.") {
                Toggle("Prévenir quand le quota est de nouveau disponible", isOn: store.$quotaAlertBack).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup("Bilan de la semaine", footer: "Envoyé le lundi à partir de 8 h, ou plus tard dans la semaine si ton Mac était éteint. Une semaine sans dépense n'a pas de bilan.") {
            SettingsRow(symbol: "calendar", title: "Recevoir le bilan de la semaine",
                        detail: "Dépense du lundi au dimanche, évolution et projet principal.") {
                Toggle("Recevoir le bilan de la semaine", isOn: store.$weekReport).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup {
            SettingsRow(symbol: "bell", title: "Tester les notifications",
                        detail: flags.noticeTesting ? "Envoi…" : flags.noticeTested && store.noticeProblem == nil
                            ? "Notification envoyée. Si elle n'apparaît pas, regarde le mode Concentration et le style des alertes d'Ember."
                            : "Envoie une notification d'essai.") {
                Button("Envoyer") {
                    flags.noticeTesting = true
                    store.notify(Notice(title: "Ember", body: "Les notifications fonctionnent.", id: "test-" + UUID().uuidString)) { _ in
                        flags.noticeTesting = false
                        flags.noticeTested = true
                    }
                }
                .disabled(flags.noticeTesting)
            }
            if let problem = store.noticeProblem {
                HStack(spacing: 12) {
                    WarningText(problem)
                    Spacer()
                    Button("Ouvrir les réglages de macOS") { Notifier.openSystemSettings() }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
    }
}

// MARK: - Compte Claude

private struct ClaudePane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if store.liveClaude { statusCard }
        SettingsGroup("Quota en direct",
                      footer: "Ember demande le quota à Claude Code, qu'il lance brièvement en arrière-plan, sans envoyer de message à Claude. Claude Code utilise sa propre connexion : Ember n'a pas accès à tes identifiants. Il faut l'avoir installé et connecté avec un abonnement Claude. Désactivé, la session 5 h est estimée à partir de ta consommation.") {
            SettingsRow(symbol: "antenna.radiowaves.left.and.right", title: "Lire le quota réel du compte Claude") {
                Toggle("Lire le quota réel du compte Claude", isOn: store.$liveClaude).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.liveClaude) { store.retryLive() }
            }
        }
    }

    private var statusCard: some View {
        let (color, symbol, title, detail): (Color, String, String, String) = switch store.liveProblem {
        case nil where store.liveStatus == "OK":
            (.green, "checkmark", "Connecté", "Le quota affiché est celui de ton compte, lu en direct.")
        case nil:
            (.gray, "hourglass", "En attente", "Première lecture en cours…")
        case .notInstalled:
            (.orange, "arrow.down.circle", "Claude Code introuvable",
             "Ember lit le quota avec Claude Code, la version du Terminal. Installe-le, puis connecte-toi avec ton abonnement Claude.")
        case .unavailable:
            (.red, "xmark", "Pas de quota", store.liveStatus)
        case .failed:
            (.orange, "exclamationmark.triangle", "Lecture impossible",
             store.liveStatus + " Ember réessaiera tout seul. Si cela dure, ouvre Claude Code pour vérifier ta connexion.")
        }
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let problem = store.liveProblem {
                    HStack {
                        Button(problem.fixTitle) { problem.fix() }.emberProminent().tint(.orange)
                        Button("Réessayer") { store.retryLive() }.disabled(store.liveRetrying)
                        if store.liveRetrying { ProgressView().controlSize(.small) }
                    }
                    .padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(color.opacity(0.3)))
    }
}

/// Connection state of the live Claude quota, as a coloured dot and a short word.
struct ClaudeLinkStatus: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let (c, t): (Color, String) = switch store.liveProblem {
        case nil: store.liveStatus == "OK" ? (.green, "Connecté") : (.gray, "En attente")
        case .notInstalled: (.orange, "Introuvable")
        case .unavailable: (.red, "Pas de quota")
        case .failed: (.orange, "Lecture impossible")
        }
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t)
        }
    }
}

// MARK: - Données et prix

/// One model actually used, with the price Ember applies to it.
struct ModelPriceRow: Identifiable {
    let model: String
    var tokens = 0
    var cost = 0.0
    var providers: Set<String> = []
    var price: PriceResult?
    var id: String { model }

    /// Groups records by model, most expensive first.
    static func rows(_ rs: [UsageRecord], cost: (UsageRecord) -> Double) -> [ModelPriceRow] {
        var acc: [String: ModelPriceRow] = [:]
        for r in rs where r.needsPrice {
            acc[r.model, default: ModelPriceRow(model: r.model)].tokens += r.totalTokens
            acc[r.model]!.cost += cost(r)
            acc[r.model]!.providers.insert(r.provider)
        }
        return acc.values.map { var v = $0; v.price = Pricing.shared.lookup(v.model); return v }
            .sorted { ($0.cost, $0.tokens, $1.model) > ($1.cost, $1.tokens, $0.model) }
    }
}

/// USD per million tokens, short: $15, $3.75, $0.30, $0.075.
func perMillion(_ v: Double) -> String {
    if v == 0 { return "$0" }
    if v >= 1, v.rounded() == v { return String(format: "$%.0f", v) }
    let cents = v * 100
    return String(format: abs(cents - cents.rounded()) < 1e-9 ? "$%.2f" : "$%.3f", v)
}

/// Badge describing where a model's price comes from.
struct PriceOrigin: View {
    let model: String
    let result: PriceResult?

    /// Table key without its vendor prefix, shown only when it differs from the model name.
    private func entry(_ key: String) -> String? {
        let short = key.split(separator: "/").last.map(String.init) ?? key
        let m = model.lowercased()
        return m == short || m.hasPrefix(short + "-20") || m == short + "[1m]" ? nil : short
    }

    var body: some View {
        let (c, s, t): (Color, String, String) = {
            guard let r = result else { return (.red, "questionmark.circle.fill", "Sans prix : compté 0 $") }
            let short = r.key.split(separator: "/").last.map(String.init) ?? r.key
            if r.approximate { return (.orange, "equal.circle", "Approché : prix de \(short)") }
            if let other = r.billedAs?.split(separator: "/").last {
                return (.blue, "arrow.triangle.branch", "Prix de \(other)")
            }
            let suffix = entry(r.key).map { " · \($0)" } ?? ""
            switch r.source {
            case .custom: return (.purple, "pencil.circle.fill", "Personnalisé" + suffix)
            case .modelsDev: return (.blue, "globe", "models.dev" + suffix)
            case .builtin: return (.teal, "shippingbox.fill", "Intégré à Ember" + suffix)
            }
        }()
        Label { Text(t).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: s) }
            .font(.caption).foregroundStyle(c)
    }
}

private struct DataPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags
    private var allTime: Bool { flags.pricesAllTime }

    var body: some View {
        let recs = allTime ? store.records : store.filtered(.month)
        let rows = ModelPriceRow.rows(recs, cost: store.cost)
        let unpriced = rows.filter { $0.price == nil && $0.tokens > 0 }
        let approx = rows.filter { $0.price?.approximate == true }

        HStack(spacing: 10) {
            tile(money(rows.reduce(0) { $0 + $1.cost }), allTime ? "Dépense totale" : "Dépense sur 30 jours", .green)
            tile(compact(rows.reduce(0) { $0 + $1.tokens }), "Tokens", .blue)
            tile("\(rows.count)", rows.count > 1 ? "Modèles utilisés" : "Modèle utilisé", .indigo)
            tile("\(unpriced.count + approx.count)", "Prix à vérifier", unpriced.isEmpty && approx.isEmpty ? .secondary : .orange)
        }

        SettingsGroup(title: "Prix des modèles utilisés",
                      footer: "Prix en USD par million de tokens. Ordre de priorité : tes prix personnalisés, puis models.dev, puis les prix intégrés à Ember, puis le prix d'un modèle de la même famille (≈). Un modèle sans prix est compté 0 $. Les prix affichés sont les prix actuels : chaque usage est compté au prix connu de son jour. Certaines requêtes longues et le mode rapide de Claude coûtent plus cher : Ember en tient compte pour les modèles indiqués dans le README, sauf si tu as fixé leur prix.") {
            Picker("Période", selection: $flags.pricesAllTime) {
                Text("30 jours").tag(false)
                Text("Tout").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } content: {
            if rows.isEmpty && store.records.isEmpty && store.refreshing {
                ProgressView("Lecture des journaux…").controlSize(.small)
                    .frame(maxWidth: .infinity).padding(20)
            } else if rows.isEmpty {
                Text("Aucune consommation sur cette période.").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(20)
            } else {
                priceTable(rows)
            }
        }

        SettingsGroup("Modifier les prix",
                      footer: "Format : {\"nom-du-modele\": [entrée, sortie, cache lu, cache écrit]}, en USD par million de tokens, nom insensible à la casse. « Cache écrit » est le prix d'un cache gardé 5 minutes : celui d'une heure en découle (× 1,6). Tes prix remplacent tous les autres.") {
            SettingsRow(symbol: "pencil", tint: .purple, title: "Mes prix personnalisés",
                        detail: "pricing-overrides.json, dans le dossier de données d'Ember.") {
                Button("Ouvrir…") {
                    if let u = Pricing.shared.ensureOverridesFile() { NSWorkspace.shared.open(u) }
                }
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: .purple, title: "Appliquer les modifications",
                        detail: !flags.pricesReloaded ? "Relit le fichier et recalcule tous les coûts."
                            : Pricing.shared.problems.isEmpty ? "Prix rechargés, coûts recalculés."
                            : "Fichier relu, avec des erreurs : coûts recalculés sans les prix ignorés.") {
                Button("Recharger") { store.reloadPrices(); flags.pricesReloaded = true }
            }
            let problems = Pricing.shared.problems
            if !problems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(problems, id: \.self) { WarningText($0) }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            SettingsRow(symbol: "globe", tint: .blue, title: "Source des prix publics",
                        detail: priceSourcesText) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
        }

        SettingsGroup("Actualiser les prix",
                      footer: "Ember télécharge la liste publique de models.dev, sans rien envoyer sur ton usage. Un nouveau prix s'applique à partir du jour où Ember l'a vu : les usages plus anciens gardent leur prix. Si tu désactives l'option, Ember garde les prix déjà connus.") {
            SettingsRow(symbol: "clock.arrow.circlepath", tint: .blue, title: "Actualiser chaque jour",
                        detail: "Sans attendre une nouvelle version d'Ember.") {
                Toggle("Actualiser les prix chaque jour", isOn: store.$autoPrices).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.autoPrices) { _, on in if on { store.refreshPrices() } }
            }
            SettingsRow(symbol: "calendar", tint: .blue, title: "Dernière vérification",
                        detail: Pricing.shared.checked.date?.formatted(.relative(presentation: .named)).capitalizedFirst ?? "Jamais") {
                if store.pricesUpdating {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Actualiser") { store.refreshPrices(force: true) }
                }
            }
            if let problem = store.pricesProblem {
                WarningText(problem).padding(.horizontal, 14).padding(.vertical, 12)
            }
        }

        SettingsGroup("Fichiers") {
            SettingsRow(symbol: "folder", title: "Dossier de données", detail: "Historiques de quota, de consommation et de prix, cache et prix personnalisés.") {
                Button("Afficher dans le Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: Paths.support)) }
            }
            SettingsRow(symbol: "square.and.arrow.up", title: "Exporter la consommation", detail: "Un fichier CSV, pour la période, l'agent, le modèle et le projet de ton choix.") {
                Button("Exporter en CSV…") { flags.export = ExportOptions() }
            }
        }
        .sheet(item: $flags.export) { o in
            ExportSheet(options: o) { flags.export = nil }.environmentObject(store)
        }

        DangerZone(flags: flags)
    }

    private var priceSourcesText: String {
        let c = Pricing.shared.counts
        var t = "\(c[.modelsDev] ?? 0) modèles tarifés par models.dev"
        if let b = c[.builtin], b > 0 { t += ", \(b) par Ember" }
        if let u = c[.custom], u > 0 { t += ", \(u) par toi" }
        return t + "."
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color == .secondary ? .primary : color)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    private func priceTable(_ rows: [ModelPriceRow]) -> some View {
        let w: CGFloat = 60
        return Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 0) {
            GridRow {
                Text("Modèle").gridColumnAlignment(.leading)
                Text("Entrée"); Text("Sortie"); Text("Cache lu"); Text("Cache écrit"); Text(allTime ? "Coût" : "Coût 30 j")
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .padding(.vertical, 8)
            ForEach(rows) { r in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            ForEach(r.providers.sorted(), id: \.self) { id in
                                if let p = store.all.providers.first(where: { $0.id == id }) {
                                    ProviderIcon(id: p.id, symbol: p.symbol, size: 14, spoken: p.name).help(p.name)
                                }
                            }
                            Text(r.model).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled)
                        }
                        PriceOrigin(model: r.model, result: r.price)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Group {
                        price(r.price?.price.input)
                        price(r.price?.price.output)
                        price(r.price?.price.cacheRead)
                        price(r.price?.price.cacheWrite)
                    }
                    .frame(width: w, alignment: .trailing)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(money(r.cost)).font(.callout.weight(.semibold))
                        Text(compact(r.tokens) + " tok").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 70, alignment: .trailing)
                }
                .monospacedDigit()
                .padding(.vertical, 8)
                .opacity(r.price == nil ? 0.75 : 1)
            }
        }
        .padding(.horizontal, 14)
    }

    private func price(_ v: Double?) -> some View {
        Text(v.map(perMillion) ?? "—").font(.callout)
            .foregroundStyle(v == nil ? .tertiary : .primary)
            .help("USD par million de tokens")
    }
}

// MARK: - Sources

private struct SourcesPane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let list = store.all.providers.filter { $0.status != .notInstalled }
        SettingsGroup(footer: "Ember lit ces fichiers en lecture seule, directement sur ton Mac. Les IA « sans données » sont installées mais ne laissent aucun compteur lisible.") {
            if list.isEmpty {
                Text("Aucune IA détectée pour l'instant.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
            }
            ForEach(list) { p in
                HStack(alignment: .top, spacing: 12) {
                    ProviderIcon(id: p.id, symbol: p.symbol, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.body.weight(.medium))
                        if case .detectedNoData(let r) = p.status {
                            Text(r).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if let w = p.warning { WarningText(w) }
                        ForEach(p.paths, id: \.self) { path in
                            Text(path).font(.caption.monospaced()).foregroundStyle(.tertiary)
                                .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                        }
                    }
                    Spacer(minLength: 12)
                    switch p.status {
                    case .active(let n):
                        badge("\(p.installed ? "Suivie" : "Historique conservé") · \(n) série\(n > 1 ? "s" : "")", p.installed ? .green : .secondary)
                    case .detectedNoData:
                        badge("Sans données", .secondary)
                    case .notInstalled: EmptyView()
                    }
                    Toggle("Afficher \(p.name)", isOn: Binding { !store.hidden.providers.contains(p.id) }
                           set: { store.hide(provider: p.id, !$0) })
                        .labelsHidden().toggleStyle(.switch).help("Afficher \(p.name)")
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        HiddenProjectsGroup()
        Text("Ce qui est masqué est toujours lu et conservé, mais ne compte plus dans les totaux, les budgets ni l'export. Les quotas d'une IA masquée disparaissent aussi de la barre des menus et des alertes.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption.weight(.medium)).foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(c.opacity(0.12), in: Capsule())
            .fixedSize()
    }
}

// MARK: - À propos

private struct AboutPane: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
            Text("Ember").font(.title.weight(.bold))
            Text("Suivi local de la consommation de tes IA de développement").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        SettingsGroup("Mises à jour", footer: "Chaque mise à jour est vérifiée (signature Ed25519) avant d'être installée ; en cas d'échec, l'ancienne version est restaurée.") {
            UpdateRow().padding(.horizontal, 14).padding(.vertical, 12)
        }
        SettingsGroup("Confidentialité") {
            SettingsRow(symbol: "lock.shield", tint: .green, title: "Calculé sur ton Mac",
                        detail: "Ember ne contacte que GitHub, pour ses mises à jour, et models.dev, pour les prix, sans envoyer tes données d'usage. Pour lire le quota Claude, il lance Claude Code, qui communique avec Anthropic.")
            SettingsRow(symbol: "chevron.left.forwardslash.chevron.right", title: "Code source") {
                Link("GitHub", destination: URL(string: "https://github.com/AlexMouth/Ember")!)
            }
            SettingsRow(symbol: "dollarsign.circle", title: "Prix des modèles") {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
        }
    }
}

// MARK: - Danger zone

/// Destructive actions, set apart in a red-bordered box below everything else.
private struct DangerZone: View {
    @ObservedObject var flags: SettingsFlags

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Zone de danger", systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "trash.fill").font(.system(size: 14)).foregroundStyle(.red).frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Effacer les historiques et le cache").fontWeight(.medium)
                        Text("Les courbes de quota des 35 derniers jours et la consommation des journaux supprimés seront perdues : elles ne peuvent pas être reconstruites.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Button(role: .destructive) { flags.resetTyped = ""; flags.confirmReset = true } label: {
                        Text("Effacer…").foregroundStyle(.red)
                    }
                    .accessibilityHint("Ouvre une confirmation avant d'effacer")
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                if let done = flags.resetDone {
                    Divider().padding(.leading, 14)
                    Label(done ? "Effacé. Les fichiers sont dans la Corbeille si tu changes d'avis."
                               : "Certains fichiers n'ont pas pu être déplacés dans la Corbeille.",
                          systemImage: done ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .font(.caption).foregroundStyle(done ? Color.secondary : Color.red)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.red.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.red.opacity(0.45), lineWidth: 1))
            Text("Les journaux de tes IA ne sont jamais touchés : la consommation et les coûts de ceux qui existent encore se recalculent au prochain scan.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(.top, 12)
    }
}

/// Guard rail before erasing: says exactly what goes and what stays, offers an export first,
/// and only enables the button once the user has typed the confirmation word.
struct ResetConfirmSheet: View {
    static let word = "EFFACER"
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags
    @Environment(\.dismiss) private var dismiss

    private var matches: Bool {
        flags.resetTyped.trimmingCharacters(in: .whitespaces).uppercased() == Self.word
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30)).foregroundStyle(.red)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Effacer les historiques ?").font(.title3.weight(.semibold))
                    Text("Cette action ne peut pas être annulée depuis Ember.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                item("xmark.circle.fill", .red, "Historique de quota (35 jours) : perdu, les courbes repartent de zéro.")
                item("xmark.circle.fill", .red, "Consommation des journaux supprimés (Claude Code, Codex, Gemini CLI) : perdue, totaux et coûts baissent d'autant.")
                item("arrow.clockwise.circle.fill", .orange, "Cache de lecture : reconstruit au prochain scan, qui sera plus long.")
                item("checkmark.circle.fill", .green, "Journaux de tes IA, réglages, prix personnalisés et historique des prix : conservés.")
                item("trash.circle.fill", .secondary, "Les fichiers (\(ByteCountFormatter.string(fromByteCount: store.resettableBytes(), countStyle: .file))) vont dans la Corbeille : tu peux encore les récupérer depuis le Finder.")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))

            VStack(alignment: .leading, spacing: 6) {
                Text("Pour confirmer, tape **\(Self.word)** ci-dessous.").font(.callout)
                TextField(Self.word, text: $flags.resetTyped)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if matches { erase() } }
                    .accessibilityLabel("Mot de confirmation")
            }

            HStack {
                Button("Exporter en CSV d'abord…") { store.export(store.all.records) }
                Spacer()
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(role: .destructive) { erase() } label: {
                    Text("Effacer définitivement")
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(!matches)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private func item(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        Label {
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
    }

    private func erase() {
        flags.resetDone = store.resetHistory()
        dismiss()
    }
}
