import Charts
import SwiftUI

// MARK: - Dashboard

final class DashState: ObservableObject {
    @Published var period = Period() {
        didSet {
            if picked?.day != period { picked = nil }  // changed by hand: nothing to go back to
            save()
        }
    }
    /// Filters picked in the rankings. The project is its key.
    @Published var model: String? { didSet { save() } }
    @Published var project: String? { didSet { save() } }
    @Published var sel: String? = "overview" {
        didSet {
            if sel != oldValue { sessions.query = "" }  // a search typed on one agent's page means nothing on another
            save()
        }
    }
    @Published var mode = tr("Mois", "Month")
    @Published var export: ExportOptions?
    /// Conversation asked for from an alert.
    @Published var opened: OpenedSession?
    /// Not published: typing a search only redraws the list.
    let sessions = SessionListState()
    /// ⌘K, not published either.
    let search = QuickSearchState()

    /// Where the page, the period, the filters and the order of the sessions are kept, nil to keep nothing.
    private var defaults: UserDefaults?
    private var saved: SavedView?

    init(defaults: UserDefaults? = nil) {
        if let defaults, let saved = SavedView(defaults) {
            sel = saved.page
            period = saved.period()
            model = saved.model
            project = saved.project
            sessions.sort = saved.sessionSort
            self.saved = saved
        }
        self.defaults = defaults  // last: what was just read is not written back
        sessions.sortChanged = { [weak self] in self?.save() }
    }

    /// A day picked in the calendar is a detour: the period it replaced is the one kept.
    private func save() {
        guard let defaults else { return }
        let now = SavedView(page: sel, period: periodBefore ?? period, model: model, project: project, sort: sessions.sort)
        guard now != saved else { return }
        saved = now
        now.save(defaults)
    }

    /// The day picked in the calendar, and the period it replaced.
    private var picked: (day: Period, before: Period)?

    /// Period to go back to, as long as the day picked in the calendar is shown.
    var periodBefore: Period? { picked?.before }

    /// Shows this day alone or, when it already is, goes back to the period it replaced.
    func pick(_ day: Date) {
        if period.onlyDay == Day.string(day) {
            period = periodBefore ?? Period()
        } else {
            let one = Period(range: .custom, from: day, to: day)
            picked = (one, periodBefore ?? period)
            period = one
        }
    }

    /// The overview of one project, over every date when it has nothing in the period shown.
    func show(project key: String, records: [UsageRecord]) {
        model = nil
        project = key
        sel = "overview"
        let f = filter(provider: nil)
        if !records.contains(where: f.contains) { period = Period() }
    }

    var isFiltered: Bool { model != nil || project != nil }
    /// Agent shown alone, if any.
    var provider: String? { sel == nil || sel == "overview" || sel == "sources" || sel == "compare" || sel == "analyses" ? nil : sel }

    func filter(provider: String?) -> UsageFilter { period.filter(provider: provider, model: model, project: project) }
}

extension Range {
    /// Name on the period buttons, short enough for the toolbar.
    var short: String {
        switch self {
        case .today: tr("Jour", "Day"); case .week: tr("7 j", "7 d"); case .month: tr("30 j", "30 d")
        case .all: tr("Tout", "All"); case .custom: tr("Dates…", "Dates…")
        }
    }
}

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
        NavigationSplitView {
            List {
                brand
                row("overview", tr("Aperçu", "Overview"), "square.grid.2x2.fill", money(store.totalCost(store.filtered(ui.period.filter()))), EmberTokens.Colors.accent)
                row("analyses", tr("Analyses", "Analyses"), "chart.xyaxis.line", "", .gray)
                row("compare", tr("Comparer", "Compare"), "arrow.left.arrow.right", "", .gray)
                if !withQuota.isEmpty {
                    SwiftUI.Section(tr("Abonnements", "Subscriptions")) {
                        ForEach(withQuota) { p in
                            let q = primaryQuota(store.quotas(for: p.id))
                            row(p.id, p.name, p.symbol, q.map { pct(100 - $0.usedPercent) } ?? "", color(for: p.id))
                        }
                    }
                }
                SwiftUI.Section("Agents") {
                    ForEach(agents) { p in row(p.id, p.name, p.symbol, money(store.totalCost(store.filtered(ui.period.filter(provider: p.id)))), color(for: p.id)) }
                }
                if !detectedOnly.isEmpty {
                    SwiftUI.Section(tr("Autres IA détectées", "Other AIs found")) {
                        ForEach(detectedOnly) { p in row(p.id, p.name, p.symbol, isRunning(p) ? tr("ouvert", "open") : "", .gray) }
                    }
                }
                let live = store.liveSessions
                if !live.isEmpty {
                    SwiftUI.Section(tr("En direct", "Live")) {
                        // Opens the page of the agent that wrote last, where its sessions are listed.
                        Button { ui.sel = live[0].provider } label: {
                            HStack {
                                Circle().fill(EmberTokens.Colors.success).frame(width: 8, height: 8)
                                    .frame(width: 26, height: 26).background(EmberTokens.Colors.success.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                Text(live.count == 1 ? tr("1 session en cours", "1 current session") : tr("\(live.count) sessions en cours", "\(live.count) current sessions")).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(money(live.reduce(0) { $0 + $1.cost })).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4).padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .help(tr("Coût total des sessions en cours", "Total cost of the current sessions"))
                    }
                }
                SwiftUI.Section(tr("Réglages", "Settings")) { row("sources", tr("Sources détectées", "Sources found"), "externaldrive.connected.to.line.below", "", .gray) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 280)
        } detail: {
            ScrollView {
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
                .frame(maxWidth: 1000).padding(pagePadding).frame(maxWidth: .infinity)
            }
            .background(AmbientBackground())
            .navigationTitle(title)
            .toolbar {
                // Always visible: one click to change the period, no menu to open.
                // Its own item, apart from the buttons: in one group « Dates… » ran into the refresh icon.
                ToolbarItem {
                    Picker(tr("Période", "Period"), selection: $ui.period.range) { ForEach(Range.allCases) { Text($0.short).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                        .help(tr("Période affichée", "Period shown"))
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItemGroup {
                    Button { AppDelegate.current?.showSearch() } label: { Image(systemName: "magnifyingglass") }
                        .help(tr("Rechercher partout", "Search everywhere") + "  ⌘K").accessibilityLabel(tr("Rechercher partout", "Search everywhere"))
                    DiscreetButton()
                    Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.help(tr("Actualiser", "Refresh")).accessibilityLabel(tr("Actualiser", "Refresh")).disabled(store.refreshing)
                    Button {
                        ui.export = ExportOptions(period: ui.period, provider: provider, model: ui.model, project: ui.project)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }.help(tr("Exporter en CSV", "Export to CSV")).accessibilityLabel(tr("Exporter en CSV", "Export to CSV"))
                    MonthPDFMenu { Image(systemName: "doc.richtext") }
                        .help(tr("Rapport PDF du mois", "Monthly PDF report")).accessibilityLabel(tr("Rapport PDF du mois", "Monthly PDF report"))
                    Button { AppDelegate.current?.showSettings() } label: { Image(systemName: "gearshape") }.help(tr("Réglages", "Settings")).accessibilityLabel(tr("Réglages", "Settings"))
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .overlay { QuickSearchOverlay(state: ui.search) }
        .sheet(item: $ui.export) { o in
            ExportSheet(options: o) { ui.export = nil }.environmentObject(store)
        }
        .sheet(item: $ui.opened) { o in
            OpenedSessionView(id: o.id) { ui.opened = nil }.environmentObject(store)
        }
    }

    /// Name of the app at the top of the sidebar.
    var brand: some View {
        HStack(spacing: 10) {
            Image(systemName: "flame.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(LinearGradient(colors: [.orange, .red], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text("Ember").font(.system(size: 15, weight: .bold, design: .rounded))
                Text(ui.period.heroName).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }

    func row(_ id: String, _ title: String, _ icon: String, _ trailing: String, _ tint: Color) -> some View {
        let on = sel == id
        return Button { ui.sel = id } label: {
            HStack(spacing: 10) {
                ProviderIcon(id: id, symbol: icon, size: 14).foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(tint.opacity(on ? 0.28 : 0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(title).fontWeight(on ? .semibold : .regular).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                Text(trailing).font(.caption.monospacedDigit().weight(on ? .semibold : .regular)).foregroundStyle(on ? .primary : .secondary)
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .help(store.sidebar.shortcut(id).map { title + "  " + $0 } ?? title)
        .background(on ? tint.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .listRowSeparator(.hidden)
    }
}
