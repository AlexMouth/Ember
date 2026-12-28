import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState

    /// Page shown: the one asked stays kept, so that it comes back with its agent.
    var sel: String {
        SavedView.page(ui.sel, providers: store.providers, quotas: Set(store.quotas.map(\.provider)),
                       hidden: store.hidden.providers, loaded: store.lastRefresh != nil)
    }
    var provider: String? { sel == "overview" || sel == "compare" || sel == "analyses" ? nil : ui.provider }

    var data: [UsageRecord] {
        store.filtered(ui.filter(provider: provider))
    }

    var detectedOnly: [ProviderInfo] { store.sidebar.detected }
    var withQuota: [ProviderInfo] { store.sidebar.withQuota }
    var agents: [ProviderInfo] { store.sidebar.agents }

    var title: String { store.pageTitle(sel) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 208)
                .padding(.leading, 12).padding(.vertical, 12)
                .ignoresSafeArea(edges: .top)  // the window's buttons sit on the card
            VStack(spacing: 0) {
                header.padding(.horizontal, pagePadding).padding(.top, 2).padding(.bottom, 10)
                if SnapshotMode.on { page.fixedSize(horizontal: false, vertical: true).frame(minHeight: 0, maxHeight: .infinity, alignment: .top).clipped() } else { ScrollView { page } }
            }
        }
        .emberInk()
        .background(AmbientBackground())
        .frame(minWidth: 900, minHeight: 600)
        .overlay { QuickSearchOverlay(state: ui.search) }
        .sheet(item: $ui.export) { o in
            ExportSheet(options: o) { ui.export = nil }.environmentObject(store).emberSheet()
        }
        .sheet(item: $ui.opened) { o in
            OpenedSessionView(id: o.id) { ui.opened = nil }.environmentObject(store).emberSheet()
        }
    }

    private var page: some View {
        Group {
            switch sel {
            case "overview": OverviewPage(data: data, ui: ui)
            case "sources": SourcesView(period: ui.period)
            case "analyses": AnalysesPage(data: data, ui: ui)
            case "compare": ComparePage()
            default:
                if store.lastRefresh == nil, store.quotas(for: sel).isEmpty { ReadingPage() }
                else if let d = detectedOnly.first(where: { $0.id == sel }) { DetectedPage(p: d) }
                else { ProviderPage(id: sel, data: data, ui: ui) }
            }
        }
        .frame(maxWidth: 1120)
        .padding(.horizontal, pagePadding).padding(.top, 6).padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            Text(title).font(.ember(17, bold: true)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            // Always visible: one click to change the period, no menu to open.
            if sel != "compare" {
                PillPicker(title: tr("Période", "Period"), options: Range.allCases, selection: $ui.period.range) { $0.short }
                    .help(tr("Période affichée", "Period shown"))
            }
            tile("magnifyingglass", tr("Rechercher partout", "Search everywhere"), hint: "  ⌘K") { AppDelegate.current?.showSearch() }
            ActivityReader(store) { a in
                tile("arrow.clockwise", tr("Actualiser", "Refresh")) { store.refresh() }.disabled(a.refreshing).opacity(a.refreshing ? 0.5 : 1)
            }
            DiscreetButton().buttonStyle(.plain).modifier(SquareTile())
            Menu {
                Button(tr("Exporter en CSV…", "Export to CSV…")) {
                    ui.export = ExportOptions(period: ui.period, provider: provider, model: ui.model, project: ui.project)
                }
                MonthPDFMenu { Text(tr("Rapport PDF du mois", "Monthly PDF report")) }
            } label: { Image(systemName: "square.and.arrow.up") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(EmberTokens.Colors.ink)
                .modifier(SquareTile())
                .help(tr("Exporter", "Export")).accessibilityLabel(tr("Exporter", "Export"))
        }
        .frame(height: 38)
    }

    private func tile(_ symbol: String, _ title: String, hint: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).modifier(SquareTile()) }
            .buttonStyle(.plain).help(title + hint).accessibilityLabel(title)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        let shape = RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "flame.fill").font(.system(size: 19)).foregroundStyle(EmberTokens.Colors.accent).accessibilityHidden(true)
                Text("Ember").font(.ember(18, bold: true))
            }
            .padding(.horizontal, 22).padding(.top, 40).padding(.bottom, 14)
            if SnapshotMode.on { rows } else { ScrollView(showsIndicators: false) { rows } }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.sidebar.color, in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.cardLine.color, lineWidth: 1))
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 3) {
            row("overview", tr("Aperçu", "Overview"))
            row("analyses", tr("Analyses", "Analyses"))
            row("compare", tr("Comparer", "Compare"))
            if !(withQuota + agents).isEmpty {
                heading(tr("Mes IA", "My AIs"))
                ForEach(withQuota) { p in
                    let i = store.urgentInfos(p.id).first
                    row(p.id, store.spokenName(p.id), i.map { pct($0.remaining) } ?? "", dot: color(for: p.id), alarm: i?.willRunOut == true)
                }
                ForEach(agents) { p in
                    row(p.id, store.spokenName(p.id), money(store.totalCost(store.filtered(ui.period.filter(provider: p.id)))), dot: color(for: p.id))
                }
            }
            if !detectedOnly.isEmpty {
                heading(tr("Autres IA détectées", "Other AIs found"))
                ForEach(detectedOnly) { p in row(p.id, p.name, isRunning(p) ? tr("ouvert", "open") : "", dot: EmberTokens.Colors.quiet) }
            }
            let live = store.liveSessions
            if !live.isEmpty {
                heading(tr("En direct", "Live"))
                // Opens the page of the agent that wrote last, where its sessions are listed.
                line(live.count == 1 ? tr("1 session", "1 session") : tr("\(live.count) sessions", "\(live.count) sessions"),
                     money(live.reduce(0) { $0 + $1.cost }), dot: EmberTokens.Colors.success, on: false) { ui.sel = live[0].provider }
                    .help(tr("Coût total des sessions en cours", "Total cost of the current sessions"))
            }
            Color.clear.frame(height: 14)
            row("sources", "Sources")
            line(tr("Réglages", "Settings"), "", on: false) { AppDelegate.current?.showSettings() }.help(tr("Réglages", "Settings") + "  ⌘,")
        }
        .padding(.horizontal, 10).padding(.bottom, 14)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(EmberTokens.Colors.muted).padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ id: String, _ title: String, _ trailing: String = "", dot: Color? = nil, alarm: Bool = false) -> some View {
        line(title, trailing, dot: dot, on: sel == id, alarm: alarm) { ui.sel = id }
            .accessibilityAddTraits(sel == id ? .isSelected : [])
            .help(store.sidebar.shortcut(id).map { title + "  " + $0 } ?? title)
    }

    private func line(_ title: String, _ trailing: String, dot: Color? = nil, on: Bool, alarm: Bool = false, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: EmberTokens.controlRadius, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 10) {
                if let dot { Circle().fill(dot).frame(width: 10, height: 10) }
                Text(title).fontWeight(on ? .semibold : .medium).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(trailing).font(.callout.monospacedDigit()).foregroundStyle(alarm ? EmberTokens.Colors.danger : EmberTokens.Colors.muted).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(on ? Palette.inner.color : .clear, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}
