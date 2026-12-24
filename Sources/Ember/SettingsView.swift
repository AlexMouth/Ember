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
    @Published var alertLogAll = false
    /// Sections of the notifications page shown open; remembered from one launch to the next.
    @Published var openAlerts = AlertSection.load()

    func toggle(_ s: AlertSection) {
        openAlerts.formSymmetricDifference([s])
        AlertSection.save(openAlerts)
    }

    /// `--settings-pane <name>` opens a given pane (used for screenshots).
    @Published var pane: SettingsPage? = CommandLine.arguments.firstIndex(of: "--settings-pane")
        .flatMap { $0 + 1 < CommandLine.arguments.count ? SettingsPage(rawValue: CommandLine.arguments[$0 + 1]) : nil } ?? .general
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, sources, claude, menuBar, alerts, data, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: tr("Général", "General")
        case .menuBar: tr("Barre des menus", "Menu bar")
        case .alerts: "Notifications"
        case .claude: tr("Compte Claude", "Claude account")
        case .data: tr("Données et prix", "Data and prices")
        case .sources: "Sources"
        case .about: tr("À propos", "About")
        }
    }

    /// Pages shown only with « Avancé » on: details most people never need.
    var advanced: Bool { self == .data }
    /// Pages with some groups hidden in « Essentiel ».
    var hasAdvancedGroups: Bool { self == .general || self == .alerts }
    var subtitle: String {
        switch self {
        case .general: tr("Démarrage, langue, raccourci et actualisation.", "Startup, language, shortcut and refresh.")
        case .menuBar: tr("Ce qu'Ember affiche à côté de la flamme et dans son menu.", "What Ember shows next to the flame and in its menu.")
        case .alerts: tr("Quotas, budgets, dépense inhabituelle et bilan de la semaine.", "Quotas, budgets, unusual spend and weekly summary.")
        case .claude: tr("Lecture du quota réel de ton abonnement Claude.", "Reading the real quota of your Claude subscription.")
        case .data: tr("Prix de chaque modèle, export et historique.", "Each model's price, export and history.")
        case .sources: tr("Les IA détectées, les fichiers lus et ce qu'Ember affiche.", "The AIs found, the files read and what Ember shows.")
        case .about: tr("Version, mises à jour et confidentialité.", "Version, updates and privacy.")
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

/// Settings shown in two levels: « Essentiel » by default, « Avancé » for everything.
enum SettingsLevel {
    static let preference = "settingsAdvanced"
}

private struct AdvancedOnly: ViewModifier {
    @AppStorage(SettingsLevel.preference) private var advanced = false
    func body(content: Content) -> some View {
        if advanced { content }
    }
}

extension View {
    /// Hides this group of settings unless « Avancé » is on.
    func advancedOnly() -> some View { modifier(AdvancedOnly()) }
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
    @AppStorage(SettingsLevel.preference) private var advanced = false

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
                        if !advanced && p.hasAdvancedGroups { hiddenNote }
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
            // An advanced page opened from elsewhere stays listed while it is shown.
            List(SettingsPage.allCases.filter { advanced || !$0.advanced || $0 == flags.pane }, selection: $flags.pane) { p in
                Label { Text(p.title) } icon: { SettingsIcon(page: p) }
                    .padding(.vertical, 2)
                    .tag(p)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            VStack(alignment: .leading, spacing: 6) {
                Picker(tr("Réglages", "Settings"), selection: $advanced) {
                    Text(tr("Essentiel", "Essential")).tag(false)
                    Text(tr("Avancé", "Advanced")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(advanced ? tr("Tous les réglages sont affichés.", "Every setting is shown.")
                              : tr("Seulement les réglages utiles au quotidien.", "Only the settings you need day to day."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.bottom, 16)
        }
        .background(SidebarMaterial().ignoresSafeArea())
    }

    private var hiddenNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(tr("D'autres réglages sont cachés sur cette page.", "More settings are hidden on this page."))
                .font(.callout).foregroundStyle(.secondary)
            Button(tr("Tout afficher", "Show all")) { advanced = true }.buttonStyle(.link)
        }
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
