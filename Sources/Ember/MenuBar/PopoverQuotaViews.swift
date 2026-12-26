import SwiftUI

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
    [EmberTokens.Colors.success, EmberTokens.Colors.warning, EmberTokens.Colors.danger][QuotaMath.alertLevel(used: used)]
}
