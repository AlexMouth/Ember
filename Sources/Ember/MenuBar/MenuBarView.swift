import SwiftUI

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
            ActivityReader(store) { a in
                if a.refreshing { ProgressView().controlSize(.small) }
                else if let t = a.lastRefresh {
                    Text(t.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Lang.locale))).font(.caption).foregroundStyle(.tertiary)
                        .help(tr("Dernière actualisation", "Last refresh"))
                }
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help(tr("Actualiser", "Refresh")).accessibilityLabel(tr("Actualiser", "Refresh")).disabled(a.refreshing)
                    .keyboardShortcut("r")
            }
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
