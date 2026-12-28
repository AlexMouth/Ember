import SwiftUI

struct MenuBarView: View {
    static let width: CGFloat = 350

    @EnvironmentObject var store: Store
    var openDashboard: () -> Void = {}
    var openSettings: (SettingsPage?) -> Void = { _ in }

    var body: some View {
        let quotas = store.popQuotas ? store.popoverQuotas : nil
        VStack(alignment: .leading, spacing: 12) {
            header(quotas.flatMap(store.popoverBadge))
            UpdateBanner { openSettings(.about) }
            if let quotas {
                if let hero = quotas.hero { QuotaHero(pid: hero) }
                QuotaLines(quotas: quotas, openDashboard: openDashboard)
                if quotas.hero == nil, store.liveClaude, store.providers.contains(where: { $0.id == "claude" && $0.installed }) {
                    QuotaMissing(provider: "claude")
                }
            }
            let live = store.popSessions ? store.liveSessions : []
            if showsSpend || !live.isEmpty { spend(live) }
            footer
        }
        .padding(16).frame(width: Self.width)
        .emberInk()
        .background(AmbientBackground(popover: true))
        .environment(\.inPopover, true)
    }

    func header(_ badge: (text: String, mood: QuotaVerdict.Mood)?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill").foregroundStyle(EmberTokens.Colors.accent).font(.title3).accessibilityHidden(true)
            Text("Ember").font(.ember(16, bold: true))
            Spacer()
            ActivityReader(store) { a in
                Button { store.refresh() } label: {
                    if a.refreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.borderless)
                .help(tr("Actualiser", "Refresh") + (a.lastRefresh.map {
                    " · " + tr("dernière actualisation à ", "last refresh at ") + $0.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Lang.locale))
                } ?? ""))
                .accessibilityLabel(tr("Actualiser", "Refresh")).disabled(a.refreshing)
                .keyboardShortcut("r")
            }
            DiscreetButton().buttonStyle(.borderless)
            if let badge { MoodBadge(text: badge.text, mood: badge.mood) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 2)
    }

    /// False when every part of the spend card is turned off or has nothing to show.
    var showsSpend: Bool {
        store.popSpend || (store.popWeek && !store.records.isEmpty) || (store.popAgents && spenders.count > 1)
    }

    /// The AIs used over 30 days, the dearest first.
    var spenders: [(ai: ProviderInfo, cost: Double)] {
        store.providers.compactMap { p -> (ai: ProviderInfo, cost: Double)? in
            let rs = store.filtered(.month, provider: p.id)
            return rs.isEmpty ? nil : (p, store.totalCost(rs))
        }.sorted { $0.cost > $1.cost }
    }

    /// Today beside the last seven days, the last 30, the AIs that cost the most, then what is running.
    func spend(_ live: [SessionInfo]) -> some View {
        let today = store.todayCost, usual = store.usualDay()
        let week = store.popWeek && !store.records.isEmpty
        let agents = store.popAgents ? spenders : []
        return VStack(alignment: .leading, spacing: 11) {
            if store.popSpend || week {
                WeekChart(days: store.week(), usual: usual, today: store.popSpend ? today : nil, bars: week,
                          note: Store.timesUsual(today, usual: usual),
                          alarm: usual.map { UnusualDay.isUnusual(today: today, usual: $0) } ?? false)
            }
            if store.popSpend {
                let month = store.filtered(.month)
                rule
                HStack {
                    Text(tr("30 jours", "30 days")).foregroundStyle(EmberTokens.Colors.muted)
                    Spacer()
                    Text(compact(store.totalTokens(month)) + " tokens").foregroundStyle(EmberTokens.Colors.muted)
                    Text(money(store.totalCost(month))).fontWeight(.semibold).frame(minWidth: 70, alignment: .trailing)
                }
                .font(.callout).monospacedDigit().accessibilityElement(children: .combine)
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
            if agents.count > 1 {
                ForEach(agents.prefix(4), id: \.ai.id) { p, c in
                    HStack(spacing: 10) {
                        Text(store.spokenName(p.id)).lineLimit(1).frame(width: 78, alignment: .leading)
                        shareBar(c / max(agents[0].cost, 0.0001), color(for: p.id))
                        Text(money(c)).monospacedDigit().frame(minWidth: 62, alignment: .trailing)
                    }
                    .font(.callout)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(p.name).accessibilityValue(money(c))
                }
            }
            if !live.isEmpty {
                if showsSpend { rule }
                PopoverSessions(sessions: live, longLimit: store.longAlert)
            }
        }
        .padding(EmberTokens.popoverPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard(radius: EmberTokens.cornerRadius)
    }

    private var rule: some View { Rectangle().fill(EmberTokens.Colors.divider).frame(height: 1).accessibilityHidden(true) }

    var footer: some View {
        HStack(spacing: 8) {
            Button { openDashboard() } label: { Text(tr("Tableau de bord", "Dashboard")).frame(maxWidth: .infinity) }
                .emberProminent().controlSize(.large).keyboardShortcut("d")
            PauseMenu(compact: true).menuStyle(.borderlessButton).tint(store.pausedUntil() == nil ? EmberTokens.Colors.ink : EmberTokens.Colors.warning)
                .foregroundStyle(store.pausedUntil() == nil ? EmberTokens.Colors.ink : EmberTokens.Colors.warning)
                .modifier(SquareTile())
            Button { openSettings(nil) } label: { Image(systemName: "slider.horizontal.3").modifier(SquareTile()) }
                .buttonStyle(.plain)
                .help(tr("Réglages", "Settings")).accessibilityLabel(tr("Réglages", "Settings")).keyboardShortcut(",")
            Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power").modifier(SquareTile()) }
                .buttonStyle(.plain)
                .help(tr("Quitter Ember", "Quit Ember")).accessibilityLabel(tr("Quitter Ember", "Quit Ember")).keyboardShortcut("q")
        }
    }
}

/// The pale square behind an icon that acts.
struct SquareTile: ViewModifier {
    var side: CGFloat = 38
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        content.font(.system(size: 14, weight: .medium)).frame(width: side, height: side)
            .background(Palette.inner.color, in: shape).contentShape(shape)
    }
}

/// The conversations going on, from any AI.
struct PopoverSessions: View {
    @EnvironmentObject var store: Store
    let sessions: [SessionInfo]
    /// Size, in thousands of tokens, above which a conversation alone shows a hint; 0 hides it.
    var longLimit = 0
    static let shown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(sessions.prefix(Self.shown)) { s in
                row(s)
            }
            if sessions.count > 1 {
                HStack {
                    let more = sessions.count - Self.shown
                    if more > 0 { Text(tr("+ \(more) autre\(more > 1 ? "s" : "")", "+ \(more) more")) }
                    Spacer()
                    if let rate = store.parallelRate(sessions), rate > 0 { Text(tr("ensemble, ", "together, ") + cents(rate) + tr(" /min", "/min")) }
                }
                .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                .help(tr("Ce que coûtent ces sessions ensemble, par minute, sur les 10 dernières minutes.", "What these sessions cost together, per minute, over the last 10 minutes."))
            }
            if sessions.count == 1, LongConversation.isLong(sessions[0], limit: longLimit) { LongConversationHint(s: sessions[0]) }
        }
    }

    private func row(_ s: SessionInfo) -> some View {
        let who = store.providerName(s.provider), cost = money(s.cost), time = durationText(s.active)
        let facts = [who, modelName(s.model), compact(s.tokens) + " tokens", "\(s.messages) messages"]
        let running = Text(tr(" en cours, \(time)", " running, \(time)")).foregroundStyle(EmberTokens.Colors.muted)
        return HStack(spacing: 6) {
            if sessions.count > 1 { Circle().fill(color(for: s.provider)).frame(width: 7, height: 7) }
            (Text(s.projectTitle) + running).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text(cost).monospacedDigit().fixedSize()
        }
        .font(.callout)
        .help(facts.joined(separator: " · "))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Session en cours, \(who), \(s.projectTitle)", "Current session, \(who), \(s.projectTitle)"))
        .accessibilityValue(cost + ", " + time)
    }
}
