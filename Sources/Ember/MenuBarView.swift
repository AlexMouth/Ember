import Charts
import SwiftUI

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
                        Label(tr("Estimation", "Estimate"), systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.orange)
                    .disabled(store.liveRetrying)
                    .help(store.liveStatus + tr("\nCliquer pour : ", "\nClick to: ") + (problem == .failed ? tr("Réessayer", "Retry") : problem.fixTitle))
                }
            }
            if let t = tight {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(t.leftText)
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        .rollingNumber(t.leftText)
                    Text(tr("% restant", "% left")).font(.callout).foregroundStyle(.secondary)
                    if qs.count > 1 { Text("· \(t.title)").font(.callout).foregroundStyle(.tertiary) }
                }
            }
            ForEach(qs) { q in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(q.title).font(.caption)
                        Spacer()
                        Text(q.reset).font(.caption).foregroundStyle(.tertiary)
                        Text(q.left == nil ? "—" : q.leftText + Lang.percent).font(.caption.weight(.semibold)).monospacedDigit()
                            .frame(minWidth: 34, alignment: .trailing)
                    }
                    shareBar((q.left ?? 0) / 100, q.used.map(quotaColor) ?? .clear)
                }
                .help(q.estimated ? SessionEstimate.note : "")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(store.providerName(pid)), \(q.title)")
                .accessibilityValue((q.left.map { String(format: tr("%.0f %% restants", "%.0f%% left"), $0) } ?? tr("niveau inconnu", "unknown level"))
                    + (q.estimated && q.left != nil ? tr(" (estimation), ", " (estimate), ") : ", ") + q.reset)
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
            if store.popQuotas {
                ForEach(quotaIDs, id: \.self) { QuotaHero(pid: $0) }
                if quotaIDs.isEmpty, store.liveClaude, store.providers.contains(where: { $0.id == "claude" && $0.installed }) {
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
            Image(systemName: "flame.fill").foregroundStyle(.orange).font(.title3).accessibilityHidden(true)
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
                .foregroundStyle(store.pausedUntil() == nil ? Color.secondary : Color.orange)
            Button { openSettings(nil) } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless).help(tr("Réglages", "Settings")).accessibilityLabel(tr("Réglages", "Settings"))
                .keyboardShortcut(",")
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
                            .font(.caption).foregroundStyle(.orange)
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
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 14)
    }

    /// `note` sits under the value, in orange when `alarm` is set.
    func stat(_ title: String, _ value: String, note: String? = nil, alarm: Bool = false, help: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
            if let note {
                Label { Text(note) } icon: { if alarm { Image(systemName: "exclamationmark.triangle.fill") } }
                    .labelStyle(.titleAndIcon).font(.caption2.weight(alarm ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(alarm ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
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
            .emberProminent().tint(.orange).controlSize(.large).keyboardShortcut("d")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                .emberGlass().controlSize(.large)
                .help(tr("Quitter Ember", "Quit Ember")).accessibilityLabel(tr("Quitter Ember", "Quit Ember")).keyboardShortcut("q")
        }
    }
}
