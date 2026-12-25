import Charts
import SwiftUI

/// One fixed color per AI, the same everywhere. Green, red and orange-as-warning stay for status,
/// so no AI but Claude (the app's own orange) gets a status-like hue.
let providerColors: [String: Color] = [
    "claude": .orange, "codex": .teal, "gemini": .indigo, "kiro": .purple, "cursor": .pink, "mistral": .blue,
]
func color(for provider: String) -> Color { providerColors[provider] ?? .gray }


/// Native-feeling grouped surface: system control background, hairline border, continuous corners.
struct InPopoverKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var inPopover: Bool {
        get { self[InPopoverKey.self] }
        set { self[InPopoverKey.self] = newValue }
    }
}

struct CardStyle: ViewModifier {
    var radius: CGFloat = 12
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency || contrast == .increased || SnapshotMode.solidCards {
            // Solid surface with a defined border: no glass, nothing shows through.
            content
                .background((tint ?? .clear).opacity(0.12), in: shape)
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.15), lineWidth: contrast == .increased ? 1 : 0.5))
        } else if #available(macOS 26, *) {
            // Liquid Glass surface, lightly tinted so it refracts the ambient backdrop.
            content.glassEffect(tint.map { .regular.tint($0.opacity(0.16)) } ?? .regular, in: shape)
        } else {
            content
                .background((tint ?? .primary).opacity(tint == nil ? 0.06 : 0.1), in: shape)
                .background(.thinMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}

final class AppearFlag: ObservableObject { @Published var shown = false }

/// Cards fade in and rise a few points the first time they show, unless motion is reduced.
struct CardAppear: ViewModifier {
    @StateObject private var flag = AppearFlag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hidden = !flag.shown && !reduceMotion && !SnapshotMode.on
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? 6 : 0)
            .onAppear {
                guard !flag.shown else { return }
                if reduceMotion { flag.shown = true } else { withAnimation(.easeOut(duration: 0.28)) { flag.shown = true } }
            }
    }
}

struct RollingNumber: ViewModifier {
    let value: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: value)
    }
}

extension View {
    @ViewBuilder func emberProminent() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }
    @ViewBuilder func emberGlass() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
    func card(radius: CGFloat = 12, tint: Color? = nil) -> some View { modifier(CardStyle(radius: radius, tint: tint)).modifier(CardAppear()) }

    /// A figure that rolls to its new value instead of jumping, unless motion is reduced.
    func rollingNumber(_ value: String) -> some View { modifier(RollingNumber(value: value)) }

    /// Groups nearby glass surfaces so they blend and render in one pass.
    @ViewBuilder func glassGroup(spacing: CGFloat = 12) -> some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { self } } else { self }
    }
}

/// Soft ember-coloured light behind the content: glass needs something to refract.
struct AmbientBackground: View {
    var strength: Double = 1
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency && contrast != .increased { GeometryReader { g in
                let w = g.size.width, h = g.size.height
                blob(.orange, 0.42 * strength, w * 0.8, x: -w * 0.3, y: -h * 0.25)
                blob(.pink, 0.28 * strength, w * 0.7, x: w * 0.5, y: h * 0.05)
                blob(.indigo, 0.30 * strength, w * 0.8, x: w * 0.05, y: h * 0.7)
            } }
        }
        .clipped().ignoresSafeArea()
    }
}

/// A soft colour blob. A radial gradient is far cheaper to composite than a blurred circle.
private func blob(_ c: Color, _ o: Double, _ d: CGFloat, x: CGFloat, y: CGFloat) -> some View {
    Circle().fill(RadialGradient(colors: [c.opacity(o), c.opacity(0)], center: .center, startRadius: 0, endRadius: d * 0.75))
        .frame(width: d * 1.5).offset(x: x - d * 0.25, y: y - d * 0.25)
}

let pagePadding: CGFloat = 28
let gridSpacing: CGFloat = 18


final class HoverState: ObservableObject { @Published var date: Date? }

/// Transparent layer over a chart that reports the date under the pointer.
func hoverLayer(_ proxy: ChartProxy, _ hover: HoverState) -> some View {
    GeometryReader { g in
        Rectangle().fill(Color.clear).contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    guard let pf = proxy.plotFrame else { return }
                    hover.date = proxy.value(atX: loc.x - g[pf].origin.x, as: Date.self)
                case .ended: hover.date = nil
                }
            }
    }
}

struct HoverTip: View {
    let lines: [(String, String)]
    var title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(lines.indices, id: \.self) { i in
                HStack(spacing: 10) {
                    Text(lines[i].0).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Text(lines[i].1).font(.caption.weight(.semibold).monospacedDigit())
                }
            }
        }
        .padding(8).frame(minWidth: 130)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

struct Badge: View {
    let text: String
    let good: Bool
    var spoken: String? = nil  // full wording, when `text` is shortened
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(good ? Color.green : Color.red).frame(width: 6, height: 6)
            Text(text).font(.caption.weight(.semibold)).foregroundStyle(good ? Color.green : Color.red).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((good ? Color.green : Color.red).opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken ?? text)
    }
}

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

func aheadText(_ i: QuotaInfo) -> String {
    i.ahead >= 0 ? decimal(i.ahead, signed: true) + tr(" pts d'avance", " pts ahead") : decimal(-i.ahead) + tr(" pts de retard", " pts behind")
}

/// "relevé du 28/11 à 8 h 04"
func readingText(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.day, .month, .hour, .minute], from: d)
    return Lang.french ? String(format: "relevé du %d/%02d à %d h %02d", c.day ?? 0, c.month ?? 0, c.hour ?? 0, c.minute ?? 0)
        : String(format: "read on %d/%d at %d:%02d", c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
}

/// Clock time of a moment in the window: the hour for a session, the day and hour for a week.
func quotaTime(_ d: Date, week: Bool) -> String {
    d.formatted(week ? Date.FormatStyle(locale: Lang.locale).weekday(.abbreviated).hour().minute()
                     : Date.FormatStyle(locale: Lang.locale).hour().minute())
}

/// "40 min", "3 h 10 min" or "2 j" for long spans.
func spanText(_ t: TimeInterval) -> String {
    t >= 48 * 3600 ? tr("\(Int(t / 86400)) j", "\(Int(t / 86400)) d") : durationText(t)
}

extension QuotaInfo {
    var isWeek: Bool { q.windowMinutes >= 1440 }

    /// "Vide vers 01:20, 40 min avant le reset", when the quota runs out before the reset.
    var emptyAlert: String? {
        guard let out = runsOutAt, out < end else { return nil }
        let t = quotaTime(out, week: isWeek), gap = spanText(end.timeIntervalSince(out))
        return tr("Vide vers \(t), \(gap) avant le reset", "Empty around \(t), \(gap) before the reset")
    }

    /// What to do: the pace that lasts until the reset, or what is left at the reset.
    var advice: String? {
        guard let p = projected else { return nil }
        if p >= 0 { return String(format: tr("Au rythme actuel : ≈ %.0f %% restants au reset", "At the current pace: ≈ %.0f%% left at the reset"), p) }
        let units = end.timeIntervalSince(now) / (isWeek ? 86400 : 3600)
        guard units > 0 else { return nil }
        let rate = decimal(remaining / units) + Lang.percent
        return isWeek ? tr("Ralentis à ≈ \(rate) par jour pour tenir jusqu'au reset", "Slow down to ≈ \(rate) a day to last until the reset")
                      : tr("Ralentis à ≈ \(rate) par heure pour tenir jusqu'au reset", "Slow down to ≈ \(rate) an hour to last until the reset")
    }

    /// Round hours (or midnights for a week) to label, the reset excluded: it gets its own label.
    var ticks: [Date] {
        let cal = Calendar.current
        let step: Calendar.Component = isWeek ? .day : .hour
        let span = end.timeIntervalSince(start)
        let every = isWeek ? max(1, Int((span / 86400 / 4).rounded(.up))) : max(1, Int((span / 3600 / 5).rounded(.up)))
        guard var t = cal.dateInterval(of: step, for: start)?.end else { return [] }
        var out: [Date] = []
        while t < end.addingTimeInterval(-span * 0.2) {  // room for the "reset" label
            out.append(t)
            t = cal.date(byAdding: step, value: every, to: t) ?? end
        }
        return out
    }
}

struct QuotaChart: View {
    let info: QuotaInfo
    var height: CGFloat = 160
    @StateObject private var hover = HoverState()

    struct P: Identifiable { let id: Int; let t: Date; let v: Double; let pace: Double }

    var pts: [P] { points(info.series) }

    func points(_ series: [(Date, Double)]) -> [P] {
        series.enumerated().map { P(id: $0.offset, t: $0.element.0, v: $0.element.1, pace: info.pace(at: $0.element.0)) }
    }

    /// End of the projected line: the reset, or the moment the quota would hit zero if sooner.
    var projEnd: (Date, Double)? {
        guard let p = info.projected else { return nil }
        if p >= 0 { return (info.end, p) }
        let used = max(info.q.usedPercent, 0.01)
        let secsUsed = info.now.timeIntervalSince(info.start)
        let toZero = info.remaining / (used / max(secsUsed, 1))
        return (min(info.end, info.now.addingTimeInterval(toZero)), 0)
    }

    struct HS { let t: Date; let v: Double; let pace: Double; let future: Bool }

    /// Sample under the pointer: measured before now, projected after.
    func hoverSample(_ h: Date) -> HS? {
        let t = min(max(h, info.start), info.end)
        if t > info.now {
            guard let e = projEnd else { return nil }
            let span = e.0.timeIntervalSince(info.now)
            let f = span > 0 ? min(t.timeIntervalSince(info.now) / span, 1) : 1
            return HS(t: t, v: info.remaining + (e.1 - info.remaining) * f, pace: info.pace(at: t), future: true)
        }
        guard let p = pts.min(by: { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }),
              abs(p.t.timeIntervalSince(t)) < info.end.timeIntervalSince(info.start) / 12 else { return nil }
        return HS(t: p.t, v: p.v, pace: p.pace, future: false)
    }

    /// "empty HH:MM" above the red point, drawn over the chart so no line crosses it.
    @ViewBuilder private func emptyLabel(_ proxy: ChartProxy) -> some View {
        if let e = projEnd, e.1 <= 0, e.0 < info.end, let frame = proxy.plotFrame {
            GeometryReader { geo in
                let plot = geo[frame]
                if let x = proxy.position(forX: e.0) {
                    Text(tr("vide ", "empty ") + quotaTime(e.0, week: info.isWeek))
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.red)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.regularMaterial, in: Capsule())
                        .fixedSize()
                        .position(x: min(max(plot.minX + x, plot.minX + 34), plot.maxX - 34), y: plot.maxY - 16)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    var body: some View {
        let fmt: Date.FormatStyle = info.q.windowMinutes >= 1440 ? Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated) : Date.FormatStyle(locale: Lang.locale).hour().minute()
        Chart {
            ForEach(points(info.seriesAndCrossings)) { p in
                AreaMark(x: .value("t", p.t), yStart: .value("a", p.pace), yEnd: .value("b", max(p.v, p.pace)), series: .value("s", "ahead"))
                    .foregroundStyle(Color.green.opacity(0.28))
                AreaMark(x: .value("t", p.t), yStart: .value("a", min(p.v, p.pace)), yEnd: .value("b", p.pace), series: .value("s", "behind"))
                    .foregroundStyle(Color.red.opacity(0.25))
            }
            LineMark(x: .value("t", info.start), y: .value("v", 100), series: .value("s", "pace"))
                .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            LineMark(x: .value("t", info.end), y: .value("v", 0), series: .value("s", "pace"))
                .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            ForEach(pts) { p in
                LineMark(x: .value("t", p.t), y: .value("v", p.v), series: .value("s", "actual"))
                    .foregroundStyle(Color.orange).lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let e = projEnd {
                // Between the forecast and the even pace: red while it falls behind, green while it stays ahead.
                let behind = e.1 < info.pace(at: e.0)
                ForEach(Array([(info.now, info.remaining), e].enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("t", p.0), yStart: .value("a", min(p.1, info.pace(at: p.0))), yEnd: .value("b", max(p.1, info.pace(at: p.0))),
                             series: .value("s", "forecast"))
                        .foregroundStyle((behind ? Color.red : Color.green).opacity(0.13))
                }
                LineMark(x: .value("t", info.now), y: .value("v", info.remaining), series: .value("s", "proj"))
                    .foregroundStyle(Color.orange.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                LineMark(x: .value("t", e.0), y: .value("v", e.1), series: .value("s", "proj"))
                    .foregroundStyle(Color.orange.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            if let e = projEnd, e.1 <= 0, e.0 < info.end {
                PointMark(x: .value("t", e.0), y: .value("v", 0)).foregroundStyle(Color.red).symbolSize(40)
            }
            RuleMark(x: .value("now", info.now)).foregroundStyle(Color.orange.opacity(0.45))
                .annotation(position: .top, alignment: .center, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    Text(tr("Maintenant", "Now")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
            PointMark(x: .value("t", info.isStale ? info.readAt ?? info.now : info.now), y: .value("v", info.remaining)).foregroundStyle(Color.orange).symbolSize(40)
            if let h = hover.date, let s = hoverSample(h) {
                RuleMark(x: .value("t", s.t)).foregroundStyle(Color.primary.opacity(0.35))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        HoverTip(lines: [(s.future ? tr("Prévu", "Forecast") : tr("Restant", "Left"), decimal(s.v) + Lang.percent),
                                         (tr("Attendu", "On pace"), decimal(s.pace) + Lang.percent),
                                         (tr("Écart", "Gap"), decimal(s.v - s.pace, signed: true) + " pts")],
                                 title: s.t.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Lang.locale)) + (s.future ? " · projection" : ""))
                    }
                PointMark(x: .value("t", s.t), y: .value("v", s.v)).foregroundStyle(s.future ? Color.orange.opacity(0.8) : Color.primary).symbolSize(36)
            }
        }
        .chartOverlay { proxy in
            ZStack(alignment: .topLeading) {
                hoverLayer(proxy, hover)
                emptyLabel(proxy)
            }
        }
        .chartXScale(domain: info.start...info.end)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 50, 100]) { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.18))
                AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))\(Lang.percent)").font(.caption2) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: info.ticks) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                // Labels that would touch are dropped; their grid lines stay.
                AxisValueLabel(format: fmt, collisionResolution: .greedy(minimumSpacing: 8)).font(.caption2)
            }
            AxisMarks(values: [info.end]) { _ in
                AxisValueLabel(anchor: .topTrailing) { Text("reset").font(.caption2.weight(.semibold)) }
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Évolution du quota restant", "Remaining quota over time"))
        .accessibilityValue(accessibilitySummary)
    }

    /// What the chart shows, in one sentence, for VoiceOver.
    var accessibilitySummary: String {
        if info.isStale, let r = info.readAt {
            return String(format: tr("%.0f %% restants, ", "%.0f%% left, "), info.remaining) + readingText(r) + tr(". Niveau inconnu depuis.", ". Level unknown since.")
        }
        var s = String(format: tr("%.0f %% restants, %.0f %% attendus à ce stade", "%.0f%% left, %.0f%% expected at this point"), info.remaining, info.pace(at: info.now))
        if let p = info.projected {
            s += p >= 0 ? String(format: tr(". Projection : %.0f %% au reset", ". Projection: %.0f%% at the reset"), p) : tr(". Projection : limite atteinte avant le reset", ". Projection: limit reached before the reset")
        }
        return s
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
                    .font(.caption.weight(.semibold)).foregroundStyle(.red)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            Text(info.advice ?? " ").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
    }

    private func level(short: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(pct(info.remaining))
                .font(.system(size: 34, weight: .semibold, design: .rounded)).tracking(-0.5).lineLimit(1)
                .rollingNumber(pct(info.remaining))
            Text(tr("restants", "left")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if info.isStale, let r = info.readAt {
                let text = readingText(r)
                Label(short ? text.replacingOccurrences(of: tr("relevé du ", "read on "), with: "") : text, systemImage: "clock.badge.exclamationmark")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange).lineLimit(1)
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
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).tracking(-0.5)
                Text(e.left == nil ? tr("niveau inconnu", "unknown level") : tr("restants", "left")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if e.isEstimated, e.left != nil {
                    Text(tr("Estimation", "Estimate")).font(.caption.weight(.semibold)).foregroundStyle(.orange)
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
        .card()
    }
}

func primaryQuota(_ qs: [QuotaWindow]) -> QuotaWindow? {
    qs.first { $0.label == "7 j" } ?? qs.filter { $0.scope == nil }.max { $0.windowMinutes < $1.windowMinutes }
        ?? qs.max { $0.windowMinutes < $1.windowMinutes }
}
