import SwiftUI

/// Settings window: the pages as tabs on top, and the page picked below, over the sky.
struct SettingsView: View {
    @EnvironmentObject var store: Store
    @StateObject private var login = LoginState()
    @ObservedObject var flags: SettingsFlags
    @AppStorage(SettingsLevel.preference) private var advanced = false

    var body: some View {
        let p = flags.pane ?? .general
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) { tabs(p, compact: false); tabs(p, compact: true) }
                .frame(maxWidth: .infinity)
                .padding(.top, 40).padding(.bottom, 14)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: EmberTokens.sectionSpacing) {
                        header(p)
                        page(p)
                        if !advanced && p.hasAdvancedGroups { hiddenNote }
                        Color.clear.frame(height: 0).id("bottom")
                    }
                    .emberSoft()  // every plain button of the pages
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(.horizontal, 32).padding(.top, 6).padding(.bottom, 32)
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
        }
        .emberInk()
        .background(AmbientBackground())
        .ignoresSafeArea()
        .frame(minWidth: 780, idealWidth: 900, minHeight: 540, idealHeight: 700)
        .sheet(isPresented: $flags.confirmReset, onDismiss: { flags.resetTyped = "" }) {
            ResetConfirmSheet(flags: flags).environmentObject(store).emberSheet()
        }
    }

    /// An advanced page opened from elsewhere stays listed while it is shown.
    private func tabs(_ p: SettingsPage, compact: Bool) -> some View {
        PillPicker(title: tr("Pages des réglages", "Settings pages"), options: SettingsPage.allCases.filter { advanced || !$0.advanced || $0 == p },
                   selection: Binding { p } set: { flags.pane = $0 }, compact: compact) { $0.title }
    }

    private var hiddenNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.horizontal.3").foregroundStyle(EmberTokens.Colors.muted).accessibilityHidden(true)
            Text(tr("D'autres réglages sont cachés sur cette page.", "More settings are hidden on this page."))
                .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            Spacer(minLength: 8)
            Button(tr("Tout afficher", "Show all")) { advanced = true }
        }
        .padding(16).emberCard(radius: EmberTokens.cornerRadius)
    }

    private func header(_ p: SettingsPage) -> some View {
        HStack(alignment: .bottom, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.title).font(EmberTokens.Typography.verdict).tracking(-0.4).accessibilityAddTraits(.isHeader)
                Text(p.subtitle).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            PillPicker(title: tr("Réglages affichés", "Settings shown"), options: [false, true], selection: $advanced, compact: true) {
                $0 ? tr("Avancé", "Advanced") : tr("Essentiel", "Essential")
            }
            .help(advanced ? tr("Tous les réglages sont affichés.", "Every setting is shown.")
                           : tr("Seulement les réglages utiles au quotidien.", "Only the settings you need day to day."))
        }
        .padding(.horizontal, 6)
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
