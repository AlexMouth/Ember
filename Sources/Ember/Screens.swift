import Charts
import SwiftUI

// MARK: - Detected-only agents

func isRunning(_ p: ProviderInfo) -> Bool {
    let apps = p.paths.filter { $0.hasSuffix(".app") }.map { expandHome($0) }
    return NSWorkspace.shared.runningApplications.contains { a in
        guard let u = a.bundleURL?.path else { return false }
        return apps.contains(u)
    }
}
func expandHome(_ s: String) -> String { (s as NSString).expandingTildeInPath }

struct DetectedRow: View {
    let p: ProviderInfo
    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(id: p.id, symbol: p.symbol, size: 16)
            Text(p.name).font(.callout)
            Spacer()
            if isRunning(p) { Circle().fill(.green).frame(width: 7, height: 7); Text("ouvert").font(.caption).foregroundStyle(.secondary) }
            else { Text("installé").font(.caption).foregroundStyle(.tertiary) }
        }
    }
}

/// Shown until the first reading ends: before that, nobody knows what an agent has to show.
struct ReadingPage: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Lecture des journaux en cours…").font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

struct DetectedPage: View {
    let p: ProviderInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProviderIcon(id: p.id, symbol: p.symbol, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.title2.weight(.semibold))
                    HStack(spacing: 6) {
                        Circle().fill(isRunning(p) ? Color.green : Color.gray).frame(width: 7, height: 7)
                        Text(isRunning(p) ? "En cours d'utilisation" : "Installé").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            Section_(title: "Suivi") {
                AnyView(VStack(alignment: .leading, spacing: 8) {
                    Text("Ember voit cette IA sur ton Mac, mais elle ne laisse aucun compteur de tokens ni de quota lisible en local (l'usage est géré côté serveur). Aucune dépense ne peut donc être calculée.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text("Lit : " + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary)
                })
            }
        }
    }
}

// MARK: - Small building blocks

struct Tile: View {
    let title: String, value: String
    var sub: String = ""
    var tint: Color = .orange
    /// Replaces `sub` when there is something to compare with.
    var change: ChangeText?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7)
                // One line, so tiles in a row keep the same height.
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.8)
            }
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.6)
            if let change, !change.long.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(change.long).lineLimit(1)
                    Text(change.short).lineLimit(1).accessibilityLabel(change.long)
                }
                .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text(sub.isEmpty ? " " : sub).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .card(tint: tint)
        .accessibilityElement(children: .combine)
        .help(change?.help ?? "")
    }
}

struct Section_: View {
    let title: String
    var trailing: String = ""
    @ViewBuilder var content: () -> AnyView
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !trailing.isEmpty { Text(trailing).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

func shareBar(_ f: Double, _ c: Color) -> some View {
    GeometryReader { g in
        ZStack(alignment: .leading) {
            Capsule().fill(Color.secondary.opacity(0.15))
            Capsule().fill(c).frame(width: max(3, g.size.width * min(max(f, 0), 1)))
        }
    }.frame(height: 5)
}

/// Quota missing: explain why and offer the opt-in.
struct QuotaMissing: View {
    @EnvironmentObject var store: Store
    let provider: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Quota indisponible", systemImage: "gauge.with.dots.needle.0percent").font(.headline)
            if provider == "claude" {
                Text("Ember n'a pas de relevé récent du quota Claude. La lecture en direct passe par Claude Code, qui doit être installé et connecté avec un abonnement Claude. L'historique se construit ensuite tout seul.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(store.liveClaude ? "Lecture activée — actualiser" : "Activer la lecture en direct") {
                        if store.liveClaude { store.retryLive() } else { store.liveClaude = true; store.refresh() }
                    }
                    .disabled(store.liveRetrying)
                    if !store.liveStatus.isEmpty { Text(store.liveStatus).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                Text("Aucun relevé de quota local récent pour cette source.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The Claude Code conversation in progress (or the latest one).
struct SessionCard: View {
    let s: SessionInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(s.isLive ? Color.green : Color.gray).frame(width: 7, height: 7)
                Text(s.isLive ? "Session en cours" : "Dernière session").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(s.isLive ? "active" : s.last.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.tertiary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(s.projectTitle).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(money(s.cost)).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            }
            HStack(spacing: 12) {
                Label(durationText(s.active), systemImage: "clock").lineLimit(1).fixedSize()
                    .help("Temps actif, sans les pauses de 10 min ou plus. Commencée le "
                          + s.start.formatted(.dateTime.day().month().hour().minute()) + ".")
                    .accessibilityLabel("Temps actif : " + durationText(s.active))
                Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                    .accessibilityLabel(compact(s.tokens) + " tokens")
                Label("\(s.messages) msg", systemImage: "bubble.left").fixedSize()
                    .accessibilityLabel("\(s.messages) messages")
                Spacer()
                Text(s.model).lineLimit(1).foregroundStyle(.tertiary)
            }.font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).card(radius: 12)
    }
}

func durationText(_ t: TimeInterval) -> String {
    let m = Int(t / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(max(m, 1)) min"
}

/// Past Claude Code sessions, which can be sorted and searched.
struct SessionHistory: View {
    @EnvironmentObject var store: Store
    @ObservedObject var ui: DashState
    @ObservedObject var list: SessionListState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let period = SessionInfo.matching(store.sessions, ui.filter(provider: "claude"))
        let all = list.sort.sorted(SessionInfo.search(period, list.query))
        let shown = all.prefix(list.count)
        if !period.isEmpty {
            Section_(title: "Sessions", trailing: list.isSearching ? "\(all.count) sur \(period.count)" : "\(period.count)") {
                AnyView(VStack(alignment: .leading, spacing: 10) {
                    if period.count > 1 || list.isSearching { controls }
                    if all.isEmpty {
                        Text("Aucune session ne correspond à « \(list.query.trimmingCharacters(in: .whitespaces)) ».")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(shown) { s in
                        row(s)
                        if s.id != shown.last?.id { Divider() }
                    }
                    if all.count > ListLength.start {
                        let more = min(all.count - shown.count, ListLength.step)
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                list.count = more > 0 ? shown.count + more : ListLength.start
                            }
                        } label: {
                            Label(more > 0 ? "Afficher \(more) de plus" : "Afficher moins",
                                  systemImage: more > 0 ? "chevron.down" : "chevron.up").font(.caption.weight(.medium))
                        }.buttonStyle(.borderless)
                    }
                    Text("Le coût et les tokens portent sur toute la session, même si elle dépasse la période choisie. Le modèle est celui du dernier message"
                         + (ui.model == nil ? "." : " : le filtre par modèle ne s'applique pas ici."))
                        .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                })
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            TextField("Rechercher dans les sessions", text: $list.query, prompt: Text("Projet ou modèle"))
                .textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 260)
            if list.isSearching {
                Button("Effacer") { list.query = "" }.buttonStyle(.borderless).fixedSize()
                    .accessibilityLabel("Effacer la recherche")
            }
            Spacer(minLength: 8)
            Picker("Trier les sessions", selection: $list.sort) {
                ForEach(SessionSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu).labelsHidden().fixedSize()
            .help("« Plus longues » compte le temps actif, sans les pauses de 10 min ou plus.")
        }
    }

    private func row(_ s: SessionInfo) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if s.isLive {
                        Circle().fill(Color.green).frame(width: 7, height: 7).accessibilityLabel("En cours")
                    }
                    Text(s.projectTitle).font(.callout.weight(.medium)).lineLimit(1)
                }
                HStack(spacing: 10) {
                    Text(s.start.formatted(.dateTime.day().month().year().hour().minute())).fixedSize()
                    Label(durationText(s.active), systemImage: "clock").fixedSize()
                        .help("Temps actif, sans les pauses de 10 min ou plus.")
                        .accessibilityLabel("Temps actif : " + durationText(s.active))
                    Label(compact(s.tokens), systemImage: "circle.grid.2x2").fixedSize()
                        .accessibilityLabel(compact(s.tokens) + " tokens")
                    Text(s.model).lineLimit(1).foregroundStyle(.tertiary)
                }
                .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 8)
            Text(money(s.cost)).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// How many rows of a long list are shown.
final class ListLength: ObservableObject {
    static let start = 5, step = 20
    @Published var count = ListLength.start
}

/// How the sessions are listed. Another order or search starts again from the first rows.
final class SessionListState: ObservableObject {
    @Published var count = ListLength.start
    @Published var sort = SessionSort.recent { didSet { if sort != oldValue { count = ListLength.start } } }
    @Published var query = "" { didSet { if query != oldValue { count = ListLength.start } } }

    var isSearching: Bool { query.contains { !$0.isWhitespace } }
}

/// Opens Terminal on Claude Code through a throwaway .command file (no Automation permission needed).
/// `/login` is for an account that is signed out or has no usable sign-in.
enum ClaudeLink {
    static let installPage = URL(string: "https://code.claude.com/docs/fr/setup")!

    /// Uses the same `claude` as the readings: nvm and others only add theirs to the PATH of interactive shells.
    static func script(login: Bool, path: String?) -> String {
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var lines = ["#!/bin/zsh -l", "clear"]
        if let path { lines.append("export PATH=\(quoted((path as NSString).deletingLastPathComponent)):\"$PATH\"") }
        if login { lines.append("echo \"Connexion de Claude Code…\"") }
        lines.append((path.map(quoted) ?? "claude") + (login ? " /login" : ""))
        return lines.joined(separator: "\n") + "\n"
    }

    static func open(login: Bool) {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ember-claude.command")
        try? script(login: login, path: ClaudeCLI.locate()).write(to: f, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        NSWorkspace.shared.open(f)
    }
}

extension LiveError.Kind {
    /// What the user can do about the problem.
    var fixTitle: String {
        switch self {
        case .notInstalled: "Installer Claude Code"
        case .unavailable: "Se connecter"
        case .failed: "Ouvrir Claude Code"
        }
    }

    func fix() {
        switch self {
        case .notInstalled: NSWorkspace.shared.open(ClaudeLink.installPage)
        case .unavailable: ClaudeLink.open(login: true)
        case .failed: ClaudeLink.open(login: false)
        }
    }
}

// MARK: - Menu bar popover

/// One provider's quota windows: the big number is the window that runs out first.
struct QuotaHero: View {
    @EnvironmentObject var store: Store
    let pid: String

    /// One line of the card. `used` is nil when the level is unknown.
    struct Row: Identifiable {
        let id: String
        let title: String
        var used: Double?
        let reset: String
        var estimated = false
        var left: Double? { used.map { max(0, 100 - $0) } }
        var leftText: String { left.map { (estimated ? "≈ " : "") + String(format: "%.0f", $0) } ?? "—" }
    }

    var rows: [Row] {
        let real = store.quotas(for: pid).sorted { ($0.windowMinutes, $0.label) < ($1.windowMinutes, $1.label) }
            .map { Row(id: $0.id, title: $0.title, used: $0.usedPercent, reset: resetText($0.resetsAt)) }
        guard pid == "claude", let e = store.sessionEstimate else { return real }
        return [Row(id: e.window.id, title: e.window.title, used: e.used, reset: e.resetLabel, estimated: e.isEstimated)] + real
    }

    var body: some View {
        let qs = rows
        let tight = qs.filter { $0.used != nil }.max { $0.used! < $1.used! }
        let problem = pid == "claude" && store.liveClaude ? store.liveProblem : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ProviderIcon(id: pid, symbol: store.providers.first { $0.id == pid }?.symbol ?? "sparkles", size: 16)
                Text(store.providerName(pid)).font(.callout.weight(.semibold))
                Spacer()
                if let problem {
                    // A failed reading is usually temporary: ask again. The other problems need the user.
                    Button { if problem == .failed { store.retryLive() } else { problem.fix() } } label: {
                        Label("Estimation", systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.orange)
                    .disabled(store.liveRetrying)
                    .help(store.liveStatus + "\nCliquer pour : " + (problem == .failed ? "Réessayer" : problem.fixTitle))
                }
            }
            if let t = tight {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(t.leftText)
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("% restant").font(.callout).foregroundStyle(.secondary)
                    if qs.count > 1 { Text("· \(t.title)").font(.callout).foregroundStyle(.tertiary) }
                }
            }
            ForEach(qs) { q in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(q.title).font(.caption)
                        Spacer()
                        Text(q.reset).font(.caption).foregroundStyle(.tertiary)
                        Text(q.left == nil ? "—" : q.leftText + " %").font(.caption.weight(.semibold)).monospacedDigit()
                            .frame(minWidth: 34, alignment: .trailing)
                    }
                    shareBar((q.left ?? 0) / 100, q.used.map(quotaColor) ?? .clear)
                }
                .help(q.estimated ? SessionEstimate.note : "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(store.providerName(pid)), \(q.title)")
                .accessibilityValue((q.left.map { String(format: "%.0f %% restants", $0) } ?? "niveau inconnu")
                    + (q.estimated && q.left != nil ? " (estimation), " : ", ") + q.reset)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 14)
    }
}

func quotaColor(used: Double) -> Color {
    [Color.green, .orange, .red][AppDelegate.alertLevel(used: used)]
}

struct MenuBarView: View {
    @EnvironmentObject var store: Store
    var openDashboard: () -> Void = {}
    var openSettings: (SettingsPage?) -> Void = { _ in }

    var quotaIDs: [String] {
        let ids = Set(store.quotas.map(\.provider))
        // The provider shown in the menu bar comes first.
        return ids.sorted { a, b in a == store.menuProvider ? true : b == store.menuProvider ? false : a < b }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            UpdateBanner { openSettings(.about) }
            ForEach(quotaIDs, id: \.self) { QuotaHero(pid: $0) }
            if quotaIDs.isEmpty, store.liveClaude, store.providers.contains(where: { $0.id == "claude" && $0.installed }) {
                QuotaMissing(provider: "claude")
            }
            if let s = store.session, s.isLive { SessionCard(s: s) }
            spend
            footer
        }
        .padding(12).frame(width: 340)
        .background(AmbientBackground(strength: 0.6))
        .environment(\.inPopover, true)
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill").foregroundStyle(.orange).font(.title3).accessibilityHidden(true)
            Text("Ember").font(.headline)
            Spacer()
            if store.refreshing { ProgressView().controlSize(.small) }
            else if let t = store.lastRefresh {
                Text(t.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.tertiary)
                    .help("Dernière actualisation")
            }
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Actualiser").accessibilityLabel("Actualiser").disabled(store.refreshing)
                .keyboardShortcut("r")
            Button { openSettings(nil) } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help("Réglages").accessibilityLabel("Réglages")
                .keyboardShortcut(",")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    /// Spend: today and 30 days, then the busiest sources (top 4).
    var spend: some View {
        let month = store.filtered(.month)
        let agents = store.providers.compactMap { p -> (ProviderInfo, Double)? in
            let rs = store.filtered(.month, provider: p.id)
            return rs.isEmpty ? nil : (p, store.totalCost(rs))
        }.sorted { $0.1 > $1.1 }
        let maxCost = max(agents.first?.1 ?? 1, 0.0001)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                stat("Aujourd'hui", money(store.todayCost))
                Spacer()
                stat("30 jours", money(store.totalCost(month)))
                Spacer()
                stat("Tokens 30 j", compact(store.totalTokens(month)))
            }
            let gaps = PriceGaps(month)
            if !gaps.missing.isEmpty {
                Button { openSettings(.data) } label: {
                    Label(gaps.shortText, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(gaps.missing.joined(separator: ", "))
                .accessibilityHint("Ouvre les réglages des prix")
            }
            if !store.records.isEmpty { WeekChart(days: store.week()) }
            if agents.count > 1 {
                Divider()
                ForEach(agents.prefix(4), id: \.0.id) { p, c in
                    HStack(spacing: 8) {
                        ProviderIcon(id: p.id, symbol: p.symbol, size: 14)
                        Text(p.name).font(.caption).lineLimit(1).frame(width: 92, alignment: .leading)
                        shareBar(c / maxCost, color(for: p.id))
                        Text(money(c)).font(.caption.monospacedDigit()).frame(width: 52, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(p.name).accessibilityValue(money(c))
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 14)
    }

    func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    var footer: some View {
        HStack {
            Button { openDashboard() } label: {
                Label("Tableau de bord", systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity)
            }
            .emberProminent().tint(.orange).controlSize(.large).keyboardShortcut("d")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                .emberGlass().controlSize(.large)
                .help("Quitter Ember").accessibilityLabel("Quitter Ember").keyboardShortcut("q")
        }
    }
}

// MARK: - Dashboard

final class DashState: ObservableObject {
    @Published var period = Period() {
        didSet {
            if picked?.day != period { picked = nil }  // changed by hand: nothing to go back to
            save()
        }
    }
    /// Filters picked in the rankings. The project is its key.
    @Published var model: String?
    @Published var project: String?
    @Published var sel: String? = "overview" { didSet { save() } }
    @Published var mode = "Mois"
    @Published var export: ExportOptions?
    /// Not published: typing a search only redraws the list.
    let sessions = SessionListState()

    /// Where the page and the period are kept, nil to keep nothing.
    private var defaults: UserDefaults?
    private var saved: SavedView?

    init(defaults: UserDefaults? = nil) {
        if let defaults, let saved = SavedView(defaults) {
            sel = saved.page
            period = saved.period()
            self.saved = saved
        }
        self.defaults = defaults  // last: what was just read is not written back
    }

    /// A day picked in the calendar is a detour: the period it replaced is the one kept.
    private func save() {
        guard let defaults else { return }
        let now = SavedView(page: sel, period: periodBefore ?? period)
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
        case "overview": return "Aperçu"
        case "sources": return "Sources détectées"
        default: return store.providerName(sel)
        }
    }

    var body: some View {
        NavigationSplitView {
            List {
                row("overview", "Aperçu", "flame.fill", money(store.totalCost(store.filtered(ui.period.filter()))), .orange)
                if !withQuota.isEmpty {
                    SwiftUI.Section("Abonnements") {
                        ForEach(withQuota) { p in
                            let q = primaryQuota(store.quotas(for: p.id))
                            row(p.id, p.name, p.symbol, q.map { String(format: "%.0f %%", 100 - $0.usedPercent) } ?? "", color(for: p.id))
                        }
                    }
                }
                SwiftUI.Section("Agents") {
                    ForEach(agents) { p in row(p.id, p.name, p.symbol, money(store.totalCost(store.filtered(ui.period.filter(provider: p.id)))), color(for: p.id)) }
                }
                if !detectedOnly.isEmpty {
                    SwiftUI.Section("Autres IA détectées") {
                        ForEach(detectedOnly) { p in row(p.id, p.name, p.symbol, isRunning(p) ? "ouvert" : "", .gray) }
                    }
                }
                SwiftUI.Section("Réglages") { row("sources", "Sources détectées", "externaldrive.connected.to.line.below", "", .gray) }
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
                    Picker("Période", selection: $ui.period.range) { ForEach(Range.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
                    Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("Actualiser").accessibilityLabel("Actualiser").disabled(store.refreshing)
                    Button {
                        ui.export = ExportOptions(period: ui.period, provider: provider, model: ui.model, project: ui.project)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }.help("Exporter en CSV").accessibilityLabel("Exporter en CSV")
                    Button { AppDelegate.current?.showSettings() } label: { Image(systemName: "gearshape") }.help("Réglages").accessibilityLabel("Réglages")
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

// MARK: - Pages

/// Models whose price is unknown (counted as $0) or taken from a model of the same family.
struct PriceGaps: Equatable {
    var missing: [String] = []
    var approximate: [String] = []

    init(_ records: [UsageRecord], lookup: (String) -> PriceResult? = { Pricing.shared.lookup($0) }) {
        for model in Set(records.filter(\.needsPrice).map(\.model)).sorted() {
            if let found = lookup(model) {
                if found.approximate { approximate.append(model) }
            } else {
                missing.append(model)
            }
        }
    }

    var shortText: String {
        missing.count == 1 ? "Total incomplet : 1 modèle sans prix" : "Total incomplet : \(missing.count) modèles sans prix"
    }
}

/// Says under the totals which models make them incomplete or approximate, with a way to set their price.
struct PriceNotice: View {
    let data: [UsageRecord]

    var body: some View {
        let gaps = PriceGaps(data)
        if !gaps.missing.isEmpty || !gaps.approximate.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if !gaps.missing.isEmpty {
                        Label(gaps.shortText + ", compté\(gaps.missing.count > 1 ? "s" : "") 0 $ (" + gaps.missing.joined(separator: ", ") + ").",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if !gaps.approximate.isEmpty {
                        Label("Prix approchés, d'après un modèle de la même famille : " + gaps.approximate.joined(separator: ", ") + ".",
                              systemImage: "equal.circle").foregroundStyle(.secondary)
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Voir les prix") { AppDelegate.current?.showSettings(.data) }.emberGlass()
            }
            .padding(14).card(radius: 14)
        }
    }
}

struct OverviewPage: View {
    @EnvironmentObject var store: Store
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    /// The likely range when there is one, then the budget.
    var forecastSub: String {
        let f = store.monthForecast
        let budget = store.monthlyBudget > 0 ? "budget \(money(store.monthlyBudget))" : ""
        guard f.hasRange else { return budget.isEmpty ? "fin de mois" : budget }
        return "\(money(f.low)) à \(money(f.high))" + (budget.isEmpty ? "" : " · " + budget)
    }

    var body: some View {
        let changes = store.changes(ui.period, model: ui.model, project: ui.project)
        VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            HStack(spacing: gridSpacing) {
                Tile(title: "Dépense (équiv. API)", value: money(store.totalCost(data)), change: changes?.cost)
                Tile(title: "Tokens", value: compact(store.totalTokens(data)), tint: .blue, change: changes?.tokens)
                Tile(title: "Rythme", value: money(store.burnRate) + "/h", sub: "3 dernières heures", tint: .red)
                Tile(title: "Projection du mois", value: money(store.monthProjection), sub: forecastSub, tint: .purple)
            }
            PriceNotice(data: data)
            let provs = Array(Set(store.quotas.map(\.provider))).sorted()
            if !provs.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)],
                          alignment: .leading, spacing: gridSpacing) {
                    ForEach(provs, id: \.self) { pid in
                        if let q = primaryQuota(store.quotas(for: pid)) {
                            QuotaPanel(info: store.info(q), height: 130)
                        }
                    }
                }
            }
            let budgets = store.budgetsFollowed
            if !budgets.isEmpty { ProjectBudgetsCard(budgets: budgets) }
            SpendChart(data: data, ui: ui, stacked: true)
            Rankings(ui: ui, provider: nil, models: "Par modèle", projects: "Par projet", tint: .orange)
        }
    }
}

struct ProviderPage: View {
    @EnvironmentObject var store: Store
    let id: String
    let data: [UsageRecord]
    @ObservedObject var ui: DashState

    var body: some View {
        let qs = store.quotas(for: id)
        let infos = qs.map { store.info($0) }
        let estimate = id == "claude" ? store.sessionEstimate : nil
        let cost = store.totalCost(data), tok = store.totalTokens(data)
        let models = store.breakdown(data, by: \.model)
        let changes = store.changes(ui.period, provider: id, model: ui.model, project: ui.project)
        return VStack(alignment: .leading, spacing: gridSpacing) {
            FilterBar(ui: ui, isEmpty: data.isEmpty)
            if infos.isEmpty {
                if id == "claude" || id == "codex" { QuotaMissing(provider: id) }
                if let estimate { SessionEstimatePanel(e: estimate) }
            } else {
                Section_(title: "Compte " + store.providerName(id)) {
                    AnyView(VStack(alignment: .leading, spacing: 10) {
                        let run = infos.first { $0.willRunOut }
                        let problem = id == "claude" ? store.liveProblem : nil
                        if run == nil, infos.contains(where: \.isStale) {
                            // No verdict from an old reading: say why, and offer the way back to real ones.
                            HStack(alignment: .firstTextBaseline) {
                                Label("Relevé ancien : impossible de dire si les limites tiendront jusqu'au reset."
                                      + (problem == nil ? "" : " " + store.liveStatus),
                                      systemImage: "clock.badge.exclamationmark")
                                    .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                if let problem {
                                    if problem == .failed {
                                        Button("Réessayer") { store.retryLive() }.emberGlass().disabled(store.liveRetrying)
                                    } else {
                                        Button(problem.fixTitle) { problem.fix() }.emberGlass()
                                    }
                                }
                            }
                        } else {
                            Label(run == nil ? "Dans les clous. Au rythme actuel, les limites tiennent jusqu'au reset."
                                             : "Attention : au rythme actuel, « \(run!.q.title) » sera épuisée avant le reset.",
                                  systemImage: run == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(run == nil ? Color.green : Color.red)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: gridSpacing), GridItem(.flexible(), spacing: gridSpacing)], spacing: gridSpacing) {
                            if let estimate { SessionEstimatePanel(e: estimate) }
                            ForEach(infos, id: \.q.id) { QuotaPanel(info: $0, height: 150) }
                        }
                    })
                }
            }
            HStack(spacing: gridSpacing) {
                Tile(title: "Dépense totale", value: money(cost), sub: "valeur équivalent API", tint: color(for: id), change: changes?.cost)
                Tile(title: "Tokens", value: compact(tok), sub: "entrée, sortie et cache", tint: .blue, change: changes?.tokens)
                Tile(title: "Tokens / $", value: cost > 0 ? compact(Int(Double(tok) / cost)) : "—", tint: .green)
                Tile(title: "Modèles", value: "\(models.count)", tint: .purple)
            }
            PriceNotice(data: data)
            SpendChart(data: data, ui: ui, stacked: false, provider: id)
            Rankings(ui: ui, provider: id, models: "Modèles", projects: "Projets", tint: color(for: id))
            TokenBreakdown(data: data)
            if id == "claude" { SessionHistory(ui: ui, list: ui.sessions) }
        }
    }
}

