import SwiftUI

/// The most critical AI: its gauge, and what it means in one sentence.
struct QuotaHero: View {
    @EnvironmentObject var store: Store
    let pid: String

    var body: some View {
        let face = store.popoverFace(pid)
        VStack(spacing: 0) {
            ArcGauge(left: face.left, pace: face.pace, colors: gaugeColors(for: pid, hot: face.verdict.mood == .fast), guess: face.verdict.mood == .guess, width: 190)
            Text(face.verdict.title).font(.ember(18)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            Text(face.verdict.detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 3)
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 4)
        .help(face.guessed ? SessionEstimate.note : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(store.providerName(pid) + ", " + face.window)
        .accessibilityValue((face.left.map { String(format: tr("%.0f %% restants. ", "%.0f%% left. "), $0) } ?? "") + face.verdict.title + ". " + face.verdict.detail)
    }
}

/// What the small window says of an AI.
struct PopoverFace {
    var left: Double?
    var pace: Double?
    var window: String
    var verdict: QuotaVerdict
    /// Id of the row shown large, left out of the lines below.
    var row: String
    /// The level comes from `SessionEstimate`.
    var guessed = false
}

extension Store {
    func popoverFace(_ pid: String) -> PopoverFace {
        let name = spokenName(pid)
        let urgent = urgentInfos(pid).first
        let rows = quotaRows(pid)
        // The estimated session leads only when it is closer to its limit and no real quota is running out.
        if let tight = QuotaRow.tightest(rows), tight.estimated, urgent?.willRunOut != true {
            let failed = liveProblem != nil && pid == "claude"
            return PopoverFace(left: tight.left, window: tight.title,
                               verdict: QuotaVerdict(mood: .guess,
                                                     title: failed ? QuotaVerdict.unreadable(name) : tr("Ta session \(name), estimée d'après ta dépense", "Your \(name) session, estimated from your spend"),
                                                     detail: tight.reset.capitalizedFirst),
                               row: tight.id, guessed: true)
        }
        guard let i = urgent else {
            return PopoverFace(window: rows.first?.title ?? "", verdict: QuotaVerdict(mood: .guess, title: QuotaVerdict.unreadable(name), detail: ""), row: rows.first?.id ?? "")
        }
        return PopoverFace(left: i.remaining, pace: i.isStale ? nil : i.expectedRemaining, window: i.q.title, verdict: .make(i, name: name), row: i.q.id)
    }

    /// The badge at the top of the small window. "All good" is only said when no other AI is about to run out.
    func popoverBadge(_ quotas: PopoverQuotas) -> (text: String, mood: QuotaVerdict.Mood)? {
        guard let hero = quotas.hero else { return nil }
        let v = popoverFace(hero).verdict
        if v.mood == .calm, let other = (quotas.lines + quotas.hidden).first(where: { urgentInfos($0).first?.willRunOut == true }) {
            return (tr("\(spokenName(other)) : trop vite", "\(spokenName(other)): too fast"), .fast)
        }
        return (v.badge, v.mood)
    }
}

/// The badge of a verdict, in its colours.
struct MoodBadge: View {
    let text: String
    let mood: QuotaVerdict.Mood
    var body: some View {
        let (front, back): (Color, Color) = switch mood {
        case .calm: (EmberTokens.Colors.success, EmberTokens.Colors.successBack)
        case .fast, .empty: (EmberTokens.Colors.danger, EmberTokens.Colors.alertBack)
        case .guess: (EmberTokens.Colors.ink, EmberTokens.Colors.track)
        }
        Text(text).font(.caption.weight(.semibold)).lineLimit(1).fixedSize().foregroundStyle(front)
            .padding(.horizontal, 10).padding(.vertical, 4).background(back, in: Capsule())
    }
}

/// The other quotas of that AI, then the other AIs, one line each. Details are in the tooltip.
struct QuotaLines: View {
    @EnvironmentObject var store: Store
    let quotas: PopoverQuotas
    var openDashboard: () -> Void = {}

    /// Lines of the hero's other windows, at most two.
    private var windows: [QuotaRow] {
        guard let hero = quotas.hero else { return [] }
        let face = store.popoverFace(hero)
        return Array(store.quotaRows(hero).filter { $0.id != face.row }.prefix(2))
    }

    var body: some View {
        let problem = quotas.hero == "claude" ? store.liveProblem : nil
        let windows = windows
        if problem != nil || !windows.isEmpty || !quotas.lines.isEmpty || !quotas.hidden.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                if let problem { fix(problem) }
                if let hero = quotas.hero {
                    ForEach(windows) { r in
                        let i = store.quotas(for: hero).first { $0.id == r.id }.map { store.info($0) }
                        line(i?.q.scope ?? i?.shortTitle ?? tr("5 heures", "5 hours"), r, info: i, pid: hero, tip: r.title + " : " + r.percentText + " · " + r.reset)
                    }
                }
                ForEach(quotas.lines, id: \.self) { other($0) }
                if !quotas.hidden.isEmpty { more }
            }
            .padding(EmberTokens.popoverPadding).frame(maxWidth: .infinity, alignment: .leading)
            .emberCard(radius: EmberTokens.cornerRadius)
        }
    }

    /// The live reading failed: a failure is usually temporary, so ask again; the other problems need the user.
    private func fix(_ problem: LiveError.Kind) -> some View {
        Button { if problem == .failed { store.retryLive() } else { problem.fix() } } label: {
            Text(problem == .failed ? tr("Réessayer maintenant", "Try again now") : problem.fixTitle).frame(maxWidth: .infinity)
        }
        .emberSoft().controlSize(.large).disabled(store.liveRetrying).help(store.liveStatus)
    }

    private func other(_ pid: String) -> some View {
        let rows = store.quotaRows(pid)
        let info = store.urgentInfos(pid).first
        let row = rows.first { $0.id == info?.q.id } ?? QuotaRow.tightest(rows)
        return line(store.spokenName(pid), row, info: info, pid: pid,
                    tip: rows.map { "\($0.title) : \($0.percentText) · \($0.reset)" }.joined(separator: "\n")
                        + (rows.contains(where: \.estimated) ? "\n" + SessionEstimate.note : ""))
    }

    private func line(_ name: String, _ row: QuotaRow?, info: QuotaInfo?, pid: String, tip: String) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.callout).lineLimit(1).frame(width: 78, alignment: .leading)
            LevelBar(value: (row?.left ?? 0) / 100, colors: [color(for: pid)], mark: info.flatMap { $0.isStale ? nil : $0.expectedRemaining / 100 })
            Text(row?.percentText ?? "—").font(.callout.weight(.semibold)).monospacedDigit()
                .foregroundStyle(info?.willRunOut == true ? EmberTokens.Colors.danger : EmberTokens.Colors.ink)
                .frame(minWidth: 46, alignment: .trailing)
                .rollingNumber(row?.percentText ?? "—", amount: row?.left)
        }
        .contentShape(Rectangle())
        .help(tip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([store.providerName(pid), row?.title].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue((row?.spoken ?? tr("niveau inconnu", "unknown level"))
            + (info?.willRunOut == true ? tr(", trop vite", ", too fast") : ""))
    }

    private var more: some View {
        let n = quotas.hidden.count, names = quotas.hidden.map(store.providerName).joined(separator: ", ")
        return Button(action: openDashboard) {
            Text(tr("et \(n) autre\(n > 1 ? "s" : "") IA", "and \(n) more")).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(names)
        .accessibilityLabel(tr("\(n) autre\(n > 1 ? "s" : "") IA : \(names)", "\(n) more: \(names)"))
        .accessibilityHint(tr("Ouvre le tableau de bord", "Opens the dashboard"))
    }
}

func quotaColor(used: Double) -> Color {
    [EmberTokens.Colors.success, EmberTokens.Colors.warning, EmberTokens.Colors.danger][QuotaMath.alertLevel(used: used)]
}
