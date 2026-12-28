import SwiftUI

/// Head of a page: what will happen at this pace, in one sentence, then the curve of the quota.
struct PaceHero: View {
    @EnvironmentObject var store: Store
    let info: QuotaInfo

    var body: some View {
        let pid = info.q.provider, name = store.spokenName(pid)
        let verdict = QuotaVerdict.make(info, name: name)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title(verdict)).font(EmberTokens.Typography.verdict).tracking(-0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verdict.mood == .guess ? verdict.detail : QuotaVerdict.sentence(info))
                        .font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let help = CardHelp.text(for: tr("Limites des abonnements", "Subscription limits")) { HelpButton(text: help) }
            }
            if pid == "claude", let problem = store.liveProblem { LiveProblemBox(problem: problem).padding(.top, 14) }
            QuotaChart(info: info, name: name, colors: gaugeColors(for: pid, hot: verdict.mood == .fast))
                .padding(.top, 18)
            if let advice = info.advice {
                Text(advice).font(.callout).foregroundStyle(EmberTokens.Colors.muted).padding(.top, 12).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(26).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .emberCard()
    }

    /// Alone on a wide page, the sentence says that it depends on the pace.
    private func title(_ v: QuotaVerdict) -> String {
        v.mood == .fast ? tr("À ce rythme, ", "At this pace, ") + v.title.lowercasedFirst : v.title
    }
}

/// The live reading of Claude failed: why, and the way back.
struct LiveProblemBox: View {
    @EnvironmentObject var store: Store
    let problem: LiveError.Kind

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(store.liveStatus).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if problem == .failed {
                Button(tr("Réessayer", "Retry")) { store.retryLive() }.emberProminent().disabled(store.liveRetrying)
            } else {
                Button(problem.fixTitle) { problem.fix() }.emberProminent()
            }
        }
        .emberAlertBox()
    }
}

/// One quota as a half circle, with its name above and what matters below.
struct QuotaGauge: View {
    let title: String
    let left: Double?
    var pace: Double? = nil
    var colors: [Color] = EmberTokens.Colors.gauge
    var guess = false
    let note: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1)
            ArcGauge(left: left, pace: pace, colors: colors, guess: guess, width: 150)
            Text(note).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue((left.map { String(format: tr("%.0f %% restants", "%.0f%% left"), $0) } ?? tr("niveau inconnu", "unknown level"))
            + (guess && left != nil ? tr(" (estimation)", " (estimate)") : "") + ", " + note)
    }
}

/// The quotas beside the curve. A click on one of them can bring its own curve.
struct GaugesCard: View {
    @EnvironmentObject var store: Store
    let title: String
    let infos: [QuotaInfo]
    var estimate: SessionEstimate? = nil
    /// Names the AI as well: the gauges come from several of them.
    var named = false
    var selected: String? = nil
    var pick: ((QuotaInfo) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(EmberTokens.Typography.cardTitle).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 14) {
                if let e = estimate {
                    QuotaGauge(title: (named ? "Claude, " : "") + tr("5 heures", "5 hours"), left: e.left, guess: e.isEstimated, note: e.resetLabel)
                        .help(e.isEstimated ? SessionEstimate.note : "")
                }
                ForEach(infos, id: \.q.id) { i in
                    if let pick {
                        Button { pick(i) } label: { gauge(i).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected == i.q.id ? .isSelected : [])
                            .help(tr("Voir la courbe de ce quota", "See this quota's curve"))
                    } else {
                        gauge(i)
                    }
                }
            }
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .emberCard()
    }

    private func gauge(_ i: QuotaInfo) -> some View {
        QuotaGauge(title: (named ? store.spokenName(i.q.provider) + ", " + i.shortTitle.lowercasedFirst : i.shortTitle),
                   left: i.remaining, pace: i.isStale ? nil : i.expectedRemaining,
                   colors: gaugeColors(for: i.q.provider, hot: i.willRunOut), guess: i.isStale,
                   note: i.isStale ? i.readAt.map(readingText) ?? "" : named ? resetText(i.q.resetsAt) : aheadText(i))
            .padding(.vertical, 8)
            .background(selected == i.q.id && infos.count > 1 ? Palette.inner.color.opacity(0.7) : .clear,
                        in: RoundedRectangle(cornerRadius: EmberTokens.cornerRadius, style: .continuous))
    }
}

/// Which quota of the page has its curve shown; nil for the most urgent.
final class QuotaPick: ObservableObject { @Published var id: String? }
