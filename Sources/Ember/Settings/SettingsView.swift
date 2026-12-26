import AppKit
import SwiftUI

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
