import SwiftUI

/// First line of a quota card. On a narrow card only the window's name stays: the icon already tells the agent.
struct QuotaHeader: View {
    let provider: String
    let symbol: String
    let name: String
    let title: String
    let reset: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(name + " · " + title)
            row(title)
        }
    }

    private func row(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            ProviderIcon(id: provider, symbol: symbol, size: 18)
            Text(text.uppercased())
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.8)
                .accessibilityLabel(name + " · " + title)
            Spacer()
            Text(reset).font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
        }
    }
}

/// A quota window with its big number, margin badge, burn-down chart and projection.
struct QuotaPanel: View {
    @EnvironmentObject var store: Store
    let info: QuotaInfo
    var height: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let pid = info.q.provider
            QuotaHeader(provider: pid, symbol: store.providers.first { $0.id == pid }?.symbol ?? "sparkles",
                        name: store.providerName(pid), title: info.q.title, reset: resetText(info.q.resetsAt))
            // One line whatever the width, so charts side by side start at the same height.
            ViewThatFits(in: .horizontal) {
                level(short: false)
                level(short: true)
            }
            .accessibilityElement(children: .combine)
            QuotaChart(info: info, height: height)
                .padding(.top, 8)  // keeps tr("Maintenant", "Now") clear of the badge
            if let alert = info.emptyAlert {
                Label(alert, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.danger)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(EmberTokens.Colors.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            Text(info.advice ?? " ").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .emberCard()
    }

    private func level(short: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(pct(info.remaining))
                .font(EmberTokens.Typography.heroNumber).tracking(-0.5).lineLimit(1)
                .rollingNumber(pct(info.remaining), amount: info.remaining)
            Text(tr("restants", "left")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if info.isStale, let r = info.readAt {
                let text = readingText(r)
                Label(short ? text.replacingOccurrences(of: tr("relevé du ", "read on "), with: "") : text, systemImage: "clock.badge.exclamationmark")
                    .font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.warning).lineLimit(1)
                    .help(tr("Ce relevé n'est plus à jour.", "This reading is out of date.") + (info.q.provider == "claude" && store.liveProblem != nil ? " " + store.liveStatus : ""))
                    .accessibilityLabel(text)
            } else {
                Badge(text: short ? (info.ahead >= 0 ? "+" : "−") + decimal(abs(info.ahead)) + " pts" : aheadText(info),
                      good: info.ahead >= 0, spoken: aheadText(info))
            }
        }
    }
}

/// Claude's 5 h session while no valid reading covers it: a level, but no curve (there is nothing measured to draw).
struct SessionEstimatePanel: View {
    let e: SessionEstimate

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            QuotaHeader(provider: "claude", symbol: "sparkles", name: "Claude Code",
                        title: e.window.title, reset: e.resetLabel)
            HStack(alignment: .firstTextBaseline) {
                Text(e.left.map { (e.isEstimated ? "≈ " : "") + pct($0) } ?? "—")
                    .font(EmberTokens.Typography.heroNumber).tracking(-0.5)
                Text(e.left == nil ? tr("niveau inconnu", "unknown level") : tr("restants", "left")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if e.isEstimated, e.left != nil {
                    Text(tr("Estimation", "Estimate")).font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.warning)
                }
            }
            shareBar((e.left ?? 0) / 100, e.used.map(quotaColor) ?? .clear)
            Text(!e.isEstimated ? tr("La prochaine session s'ouvrira à ton prochain message.", "The next session will open with your next message.")
                 : e.left == nil ? tr("Pas assez de sessions passées pour estimer le niveau.", "Not enough past sessions to estimate the level.") : SessionEstimate.note)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .emberCard()
    }
}

func primaryQuota(_ qs: [QuotaWindow]) -> QuotaWindow? {
    qs.first { $0.label == "7 j" } ?? qs.filter { $0.scope == nil }.max { $0.windowMinutes < $1.windowMinutes }
        ?? qs.max { $0.windowMinutes < $1.windowMinutes }
}
