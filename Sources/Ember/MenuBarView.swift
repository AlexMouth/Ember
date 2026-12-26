import Charts
import SwiftUI

// MARK: - Menu bar popover

/// Which AIs the popover shows: the most critical one large, a few compact lines, the rest behind "…".
struct PopoverQuotas: Equatable {
    /// Hero included.
    static let maxVisible = 3
    var hero: String?
    var lines: [String] = []
    var hidden: [String] = []

    /// `levels` holds, per AI, the used percentage of its tightest window; nil when no level is known.
    /// Most used first; at the same level the AI chosen for the menu bar wins, then the alphabet.
    init(levels: [String: Double?], preferred: String) {
        let ids = levels.keys.sorted { a, b in
            let ua = levels[a].flatMap { $0 } ?? -1, ub = levels[b].flatMap { $0 } ?? -1
            if ua != ub { return ua > ub }
            if (a == preferred) != (b == preferred) { return a == preferred }
            return a < b
        }
        hero = ids.first
        lines = Array(ids.dropFirst().prefix(Self.maxVisible - 1))
        hidden = Array(ids.dropFirst(Self.maxVisible))
    }
}

/// One quota window as the popover shows it. `used` is nil when the level is unknown.
struct QuotaRow: Identifiable {
    let id: String
    let title: String
    var used: Double?
    let reset: String
    var estimated = false
    var left: Double? { used.map { max(0, 100 - $0) } }
    var leftText: String { left.map { (estimated ? "≈ " : "") + String(format: "%.0f", $0) } ?? "—" }
    var percentText: String { left == nil ? "—" : leftText + Lang.percent }
    /// Spoken by VoiceOver: level, whether it is a guess, reset.
    var spoken: String {
        (left.map { String(format: tr("%.0f %% restants", "%.0f%% left"), $0) } ?? tr("niveau inconnu", "unknown level"))
            + (estimated && left != nil ? tr(" (estimation), ", " (estimate), ") : ", ") + reset
    }

    /// The window that runs out first.
    static func tightest(_ rows: [QuotaRow]) -> QuotaRow? {
        rows.filter { $0.used != nil }.max { $0.used! < $1.used! }
    }
}

extension Store {
    /// Quota windows of one AI, shortest first, with the estimated Claude session when there is one.
    func quotaRows(_ pid: String) -> [QuotaRow] {
        let real = quotas(for: pid).sorted { ($0.windowMinutes, $0.label) < ($1.windowMinutes, $1.label) }
            .map { QuotaRow(id: $0.id, title: $0.title, used: $0.usedPercent, reset: resetText($0.resetsAt)) }
        guard pid == "claude", let e = sessionEstimate else { return real }
        return [QuotaRow(id: e.window.id, title: e.window.title, used: e.used, reset: e.resetLabel, estimated: e.isEstimated)] + real
    }

    /// Every AI with a quota, ranked for the popover.
    var popoverQuotas: PopoverQuotas {
        let ids = Set(quotas.map(\.provider))
        return PopoverQuotas(levels: Dictionary(uniqueKeysWithValues: ids.map { ($0, QuotaRow.tightest(quotaRows($0))?.used) }), preferred: menuProvider)
    }
}

/// Shown when the live Claude reading fails: the level is then a guess, and a click fixes it or tries again.
struct QuotaProblemButton: View {
    @EnvironmentObject var store: Store
    let pid: String
    var compact = false
    var body: some View {
        if pid == "claude", store.liveClaude, let problem = store.liveProblem {
            // A failed reading is usually temporary: ask again. The other problems need the user.
            Button { if problem == .failed { store.retryLive() } else { problem.fix() } } label: {
                let label = Label(tr("Estimation", "Estimate"), systemImage: "exclamationmark.triangle.fill")
                if compact { label.labelStyle(.iconOnly) } else { label }
            }
            .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(EmberTokens.Colors.warning)
            .disabled(store.liveRetrying)
            .help(store.liveStatus + tr("\nCliquer pour : ", "\nClick to: ") + (problem == .failed ? tr("Réessayer", "Retry") : problem.fixTitle))
        }
    }
}

/// The most critical AI, large: the big number is the window that runs out first.
struct QuotaHero: View {
    @EnvironmentObject var store: Store
    let pid: String

    var body: some View {
        let qs = store.quotaRows(pid)
        let tight = QuotaRow.tightest(qs)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ProviderIcon(id: pid, symbol: store.providers.first { $0.id == pid }?.symbol ?? "sparkles", size: 16)
                Text(store.providerName(pid)).font(EmberTokens.Typography.cardTitle)
                Spacer()
                QuotaProblemButton(pid: pid)
            }
            if let t = tight {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(t.leftText)
                        .font(EmberTokens.Typography.heroNumber).monospacedDigit()
                        .rollingNumber(t.leftText, amount: t.left)
                    Text(tr("% restant", "% left")).font(EmberTokens.Typography.body).foregroundStyle(.secondary)
                    if qs.count > 1 { Text("· \(t.title)").font(EmberTokens.Typography.body).foregroundStyle(.tertiary) }
                }
            }
            ForEach(qs) { q in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(q.title).font(.caption)
                        Spacer()
                        Text(q.reset).font(.caption).foregroundStyle(.tertiary)
                        // With a single window, the big figure above already says it.
                        if qs.count > 1 {
                            Text(q.percentText).font(.caption.weight(.semibold)).monospacedDigit()
                                .frame(minWidth: 34, alignment: .trailing)
                        }
                    }
                    shareBar((q.left ?? 0) / 100, q.used.map(quotaColor) ?? .clear)
                }
                .help(q.estimated ? SessionEstimate.note : "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(store.providerName(pid)), \(q.title)")
                .accessibilityValue(q.spoken)
            }
        }
        .padding(EmberTokens.cardPadding)
        .emberHero(tint: tight?.used.map(quotaColor) ?? .gray, radius: EmberTokens.cardRadius)
    }
}

/// The other AIs, one line each: icon, name, small bar, what is left. Details are in the tooltip.
struct QuotaLines: View {
    @EnvironmentObject var store: Store
    let quotas: PopoverQuotas
    var openDashboard: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(quotas.lines, id: \.self) { line($0) }
            if !quotas.hidden.isEmpty { more }
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }

    private func line(_ pid: String) -> some View {
        let rows = store.quotaRows(pid)
        let tight = QuotaRow.tightest(rows)
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                ProviderIcon(id: pid, symbol: store.providers.first { $0.id == pid }?.symbol ?? "sparkles", size: 14)
                Text(store.providerName(pid)).font(.caption).lineLimit(1).frame(width: 92, alignment: .leading)
                shareBar((tight?.left ?? 0) / 100, tight?.used.map(quotaColor) ?? .clear)
                Text(tight?.percentText ?? "—").font(.caption.weight(.semibold)).monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
                    .rollingNumber(tight?.percentText ?? "—", amount: tight?.left)
            }
            .contentShape(Rectangle())
            .help(rows.map { "\($0.title) : \($0.percentText) · \($0.reset)" }.joined(separator: "\n")
                + (rows.contains(where: \.estimated) ? "\n" + SessionEstimate.note : ""))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([store.providerName(pid), tight?.title].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(tight?.spoken ?? tr("niveau inconnu", "unknown level"))
            QuotaProblemButton(pid: pid, compact: true)
        }
    }

    private var more: some View {
        let n = quotas.hidden.count, names = quotas.hidden.map(store.providerName).joined(separator: ", ")
        return Button(action: openDashboard) {
            HStack(spacing: 8) {
                Text("…").font(.caption.weight(.bold)).frame(width: 14)
                Text(tr("\(n) autre\(n > 1 ? "s" : "") IA", "\(n) more")).font(.caption)
                Spacer()
            }
            .foregroundStyle(.secondary).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(names)
        .accessibilityLabel(tr("\(n) autre\(n > 1 ? "s" : "") IA : \(names)", "\(n) more: \(names)"))
        .accessibilityHint(tr("Ouvre le tableau de bord", "Opens the dashboard"))
    }
}

func quotaColor(used: Double) -> Color {
    [EmberTokens.Colors.success, EmberTokens.Colors.warning, EmberTokens.Colors.danger][AppDelegate.alertLevel(used: used)]
}

struct MenuBarView: View {
    @EnvironmentObject var store: Store
    var openDashboard: () -> Void = {}
    var openSettings: (SettingsPage?) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            UpdateBanner { openSettings(.about) }
            if store.popQuotas {
                let quotas = store.popoverQuotas
                if let hero = quotas.hero { QuotaHero(pid: hero) }
                if !quotas.lines.isEmpty { QuotaLines(quotas: quotas, openDashboard: openDashboard) }
                if quotas.hero == nil, store.liveClaude, store.providers.contains(where: { $0.id == "claude" && $0.installed }) {
                    QuotaMissing(provider: "claude")
                }
            }
            if store.popSessions {
                let live = store.liveSessions
                if live.count == 1, let s = live.first { SessionCard(s: s, longLimit: store.longAlert) }
                else if live.count > 1 { LiveSessions(sessions: live) }
            }
            if showsSpend { spend }
            footer
        }
        .padding(12).frame(width: 340)
        .background(AmbientBackground(strength: 0.6))
        .environment(\.inPopover, true)
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill").foregroundStyle(EmberTokens.Colors.accent).font(.title3).accessibilityHidden(true)
            Text("Ember").font(.headline)
            Spacer()
            if store.refreshing { ProgressView().controlSize(.small) }
            else if let t = store.lastRefresh {
                Text(t.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Lang.locale))).font(.caption).foregroundStyle(.tertiary)
                    .help(tr("Dernière actualisation", "Last refresh"))
            }
            Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help(tr("Actualiser", "Refresh")).accessibilityLabel(tr("Actualiser", "Refresh")).disabled(store.refreshing)
                .keyboardShortcut("r")
            DiscreetButton().buttonStyle(.borderless)
            PauseMenu(compact: true).buttonStyle(.borderless)
                .foregroundStyle(store.pausedUntil() == nil ? Color.secondary : EmberTokens.Colors.warning)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }

    /// False when every part of the spend card is turned off or has nothing to show.
    var showsSpend: Bool {
        store.popSpend || (store.popWeek && !store.records.isEmpty)
            || (store.popAgents && store.providers.filter { !store.filtered(.month, provider: $0.id).isEmpty }.count > 1)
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
            let today = store.todayCost, usual = store.usualDay()
            if store.popSpend {
                HStack(alignment: .firstTextBaseline) {
                    stat(tr("Aujourd'hui", "Today"), money(today), note: Store.timesUsual(today, usual: usual),
                         alarm: usual.map { UnusualDay.isUnusual(today: today, usual: $0) } ?? false,
                         help: usual.map { tr("Journée habituelle : \(money($0)), la médiane de tes jours avec dépense.",
                                              "Usual day: \(money($0)), the median of your days with spend.") })
                    Spacer()
                    stat(tr("30 jours", "30 days"), money(store.totalCost(month)))
                    Spacer()
                    stat(tr("Tokens 30 j", "Tokens 30 d"), compact(store.totalTokens(month)))
                }
                let gaps = PriceGaps(month)
                if !gaps.missing.isEmpty {
                    Button { openSettings(.data) } label: {
                        Label(gaps.shortText, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(EmberTokens.Colors.warning)
                            .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(gaps.missing.joined(separator: ", "))
                    .accessibilityHint(tr("Ouvre les réglages des prix", "Opens the price settings"))
                }
            }
            if store.popWeek, !store.records.isEmpty { WeekChart(days: store.week(), usual: usual) }
            if store.popAgents, agents.count > 1 {
                if store.popSpend || store.popWeek { Divider() }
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
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }

    /// `note` sits under the value, in orange when `alarm` is set.
    func stat(_ title: String, _ value: String, note: String? = nil, alarm: Bool = false, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().rollingNumber(value)
            if let note {
                Label { Text(note) } icon: { if alarm { Image(systemName: "exclamationmark.triangle.fill") } }
                    .labelStyle(.titleAndIcon).font(.caption2.weight(alarm ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(alarm ? AnyShapeStyle(EmberTokens.Colors.warning) : AnyShapeStyle(.tertiary))
            }
        }
        .help(help ?? "")
        .accessibilityElement(children: .combine)
    }

    var footer: some View {
        HStack {
            Button { openDashboard() } label: {
                Label(tr("Tableau de bord", "Dashboard"), systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity)
            }
            .emberProminent().tint(EmberTokens.Colors.accent).controlSize(.large).keyboardShortcut("d")
            Button { openSettings(nil) } label: {
                Label(tr("Réglages", "Settings"), systemImage: "gearshape")
            }
            .emberGlass().controlSize(.large).keyboardShortcut(",")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                .emberGlass().controlSize(.large)
                .help(tr("Quitter Ember", "Quit Ember")).accessibilityLabel(tr("Quitter Ember", "Quit Ember")).keyboardShortcut("q")
        }
    }
}
