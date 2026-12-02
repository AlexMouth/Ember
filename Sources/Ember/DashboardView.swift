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
    /// Not published: typing a search only redraws the list.
    let sessions = SessionListState()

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

    var isFiltered: Bool { model != nil || project != nil }
    /// Agent shown alone, if any.
    var provider: String? { sel == nil || sel == "overview" || sel == "sources" ? nil : sel }

    func filter(provider: String?) -> UsageFilter { period.filter(provider: provider, model: model, project: project) }
}

struct DashboardView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState

    /// Page shown: the one asked stays kept, so that it comes back with its agent.
    var sel: String {
        SavedView.page(ui.sel, providers: store.providers, quotas: Set(store.quotas.map(\.provider)),
                       hidden: store.hidden.providers, loaded: store.lastRefresh != nil)
    }
    var provider: String? { sel == "overview" ? nil : ui.provider }

    var data: [UsageRecord] {
        store.filtered(ui.filter(provider: provider))
    }

    var detectedOnly: [ProviderInfo] {
        store.providers.filter { p in
            if case .detectedNoData = p.status { return store.quotas(for: p.id).isEmpty }
            return false
        }
    }
    var withQuota: [ProviderInfo] { store.providers.filter { !store.quotas(for: $0.id).isEmpty } }
    var agents: [ProviderInfo] {
        store.providers.filter { p in
            if case .active = p.status { return store.quotas(for: p.id).isEmpty }
            return false
        }
    }

    var title: String {
        switch sel {
        case "overview": return tr("Aperçu", "Overview")
        case "sources": return tr("Sources détectées", "Sources found")
        default: return store.providerName(sel)
        }
    }

    var body: some View {
        NavigationSplitView {
            List {
                row("overview", tr("Aperçu", "Overview"), "flame.fill", money(store.totalCost(store.filtered(ui.period.filter()))), .orange)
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
                SwiftUI.Section(tr("Réglages", "Settings")) { row("sources", tr("Sources détectées", "Sources found"), "externaldrive.connected.to.line.below", "", .gray) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            ScrollView {
                Group {
                    switch sel {
                    case "overview": OverviewPage(data: data, ui: ui)
                    case "sources": SourcesView()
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
                ToolbarItemGroup {
                    Picker(tr("Période", "Period"), selection: $ui.period.range) { ForEach(Range.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
                    Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.help(tr("Actualiser", "Refresh")).accessibilityLabel(tr("Actualiser", "Refresh")).disabled(store.refreshing)
                    Button {
                        ui.export = ExportOptions(period: ui.period, provider: provider, model: ui.model, project: ui.project)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }.help(tr("Exporter en CSV", "Export to CSV")).accessibilityLabel(tr("Exporter en CSV", "Export to CSV"))
                    Button { AppDelegate.current?.showSettings() } label: { Image(systemName: "gearshape") }.help(tr("Réglages", "Settings")).accessibilityLabel(tr("Réglages", "Settings"))
                }
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(item: $ui.export) { o in
            ExportSheet(options: o) { ui.export = nil }.environmentObject(store)
        }
    }

    func row(_ id: String, _ title: String, _ icon: String, _ trailing: String, _ tint: Color) -> some View {
        Button { ui.sel = id } label: {
            HStack {
                ProviderIcon(id: id, symbol: icon, size: 18).foregroundStyle(tint).frame(width: 22)
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                Text(trailing).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4).padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel == id ? .isSelected : [])
        .background(sel == id ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .listRowSeparator(.hidden)
    }
}
