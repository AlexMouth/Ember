import SwiftUI

func isRunning(_ p: ProviderInfo) -> Bool {
    let apps = p.paths.filter { $0.hasSuffix(".app") }.map { expandHome($0) }
    return NSWorkspace.shared.runningApplications.contains { a in
        guard let u = a.bundleURL?.path else { return false }
        return apps.contains(u)
    }
}

/// Several conversations going at once, from any agent: one compact row each.
struct LiveSessions: View {
    @EnvironmentObject var store: Store
    let sessions: [SessionInfo]
    /// In the window there is room for the model; the popover keeps it in the tooltip.
    var showModel = false
    /// Spend per minute of them all; read from the store when not given.
    var perMinute: Double? = nil
    static let shown = 5

    var body: some View {
        let rate = perMinute ?? store.parallelRate(sessions)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(EmberTokens.Colors.success).frame(width: 7, height: 7)
                Text(tr("Sessions en cours", "Current sessions")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let rate, rate > 0 {
                    Label(cents(rate) + tr(" /min", "/min"), systemImage: "speedometer").labelStyle(.titleAndIcon)
                        .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(EmberTokens.Colors.warning)
                        .help(tr("Ce que coûtent ces sessions ensemble, par minute, sur les 10 dernières minutes.", "What these sessions cost together, per minute, over the last 10 minutes."))
                }
                Text(money(sessions.reduce(0) { $0 + $1.cost })).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                    .help(tr("Coût total des sessions en cours", "Total cost of the current sessions"))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tr("\(sessions.count) sessions en cours", "\(sessions.count) current sessions"))
            ForEach(sessions.prefix(Self.shown)) { s in row(s) }
            if sessions.count > Self.shown {
                let more = sessions.count - Self.shown
                Text(more == 1 ? tr("+ 1 autre", "+ 1 more") : tr("+ \(more) autres", "+ \(more) more"))
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
    }

    func row(_ s: SessionInfo) -> some View {
        let name = store.providerName(s.provider)
        return HStack(spacing: 8) {
            ProviderIcon(id: s.provider, symbol: store.providers.first { $0.id == s.provider }?.symbol ?? "sparkles", size: 14)
                .help(name)
            Text(s.projectTitle).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            if showModel { Text(modelName(s.model)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Text(durationText(s.active)).font(.caption).foregroundStyle(.tertiary).lineLimit(1).fixedSize()
                .help(tr("Temps actif, sans les pauses de 10 min ou plus.", "Active time, without breaks of 10 min or more."))
            Text(money(s.cost)).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).fixedSize()
                .frame(minWidth: 52, alignment: .trailing)
        }
        .help(s.model)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(s.projectTitle)")
        .accessibilityValue(money(s.cost) + ", " + durationText(s.active))
    }
}
