import Charts
import SwiftUI

struct QuotaChart: View {
    let info: QuotaInfo
    /// The AI, for the "without Claude" zone.
    let name: String
    var colors: [Color] = EmberTokens.Colors.hotGauge
    var height: CGFloat = 180
    @StateObject private var hover = HoverState()

    struct P: Identifiable { let id: Int; let t: Date; let v: Double; let pace: Double }

    /// Every reading, for the one under the pointer; only `outline` is drawn.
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

    /// Name of the stretch without any quota, written inside it, or above its start when it is too narrow.
    @ViewBuilder private func emptyLabel(_ proxy: ChartProxy) -> some View {
        if let e = projEnd, e.1 <= 0, e.0 < info.end, let frame = proxy.plotFrame {
            GeometryReader { geo in
                let plot = geo[frame]
                if let x = proxy.position(forX: e.0) {
                    let room = plot.width - x
                    if room >= 84 {
                        VStack(spacing: 1) {
                            Text(QuotaVerdict.spanHours(info.end.timeIntervalSince(e.0))).font(.ember(17, bold: true))
                            Text(tr("sans \(name)", "without \(name)")).font(.caption)
                        }
                        .foregroundStyle(EmberTokens.Colors.danger).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: room - 8)
                        .position(x: plot.minX + x + room / 2, y: plot.minY + 30)
                    } else {
                        Text(tr("vide ", "empty ") + quotaTime(e.0, week: info.isWeek))
                            .font(.caption2.weight(.semibold)).foregroundStyle(EmberTokens.Colors.danger)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(EmberTokens.Colors.panel, in: Capsule())
                            .fixedSize()
                            .position(x: min(max(plot.minX + x, plot.minX + 40), plot.maxX - 40), y: plot.maxY - 16)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var line: Color { colors.last ?? EmberTokens.Colors.accent }

    var body: some View {
        // Days by name within a week, by date beyond.
        let base = Date.FormatStyle(locale: Lang.locale)
        let fmt: Date.FormatStyle = info.q.windowMinutes > 7 * 1440 ? base.day().month(.abbreviated) : info.isWeek ? base.weekday(.abbreviated) : base.hour().minute()
        // Two points almost at the same place make the smooth curve overshoot.
        let gap = info.end.timeIntervalSince(info.start) / 400
        let readings = points(info.outline.reduce(into: []) { kept, p in
            if let last = kept.last, p.0.timeIntervalSince(last.0) < gap { return }
            kept.append(p)
        })
        Chart {
            if let e = projEnd, e.1 <= 0, e.0 < info.end {
                RectangleMark(xStart: .value("a", e.0), xEnd: .value("b", info.end), yStart: .value("c", 0), yEnd: .value("d", 100))
                    .foregroundStyle(EmberTokens.Colors.alertBack).cornerRadius(10)
            }
            ForEach(readings) { p in
                AreaMark(x: .value("t", p.t), yStart: .value("a", 0), yEnd: .value("b", p.v), series: .value("s", "left"))
                    .foregroundStyle(LinearGradient(colors: [line.opacity(0.5), line.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            pace
            ForEach(readings) { p in
                LineMark(x: .value("t", p.t), y: .value("v", p.v), series: .value("s", "actual"))
                    .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            projection
            nowPoint
            hovered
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
            AxisMarks(position: .leading, values: [0, 50, 100]) { _ in AxisGridLine().foregroundStyle(EmberTokens.Colors.track.opacity(0.6)) }
        }
        .chartXAxis {
            AxisMarks(values: info.ticks) { _ in
                // Labels that would touch are dropped.
                AxisValueLabel(format: fmt, collisionResolution: .greedy(minimumSpacing: 8)).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
            }
            AxisMarks(values: [info.end]) { _ in
                AxisValueLabel(anchor: .topTrailing) { Text("reset").font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.muted) }
            }
        }
        .frame(minHeight: height, idealHeight: height, maxHeight: .infinity)  // taller beside a taller card
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Évolution du quota restant", "Remaining quota over time"))
        .accessibilityValue(accessibilitySummary)
    }

    /// An even burn down to the reset.
    @ChartContentBuilder private var pace: some ChartContent {
        ForEach([(info.start, 100.0), (info.end, 0.0)], id: \.0) { p in
            LineMark(x: .value("t", p.0), y: .value("v", p.1), series: .value("s", "pace"))
                .foregroundStyle(EmberTokens.Colors.muted.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
        }
    }

    @ChartContentBuilder private var projection: some ChartContent {
        if let e = projEnd {
            ForEach([(info.now, info.remaining), e], id: \.0) { p in
                LineMark(x: .value("t", p.0), y: .value("v", p.1), series: .value("s", "proj"))
                    .foregroundStyle(line).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.5, 7]))
            }
        }
    }

    @ChartContentBuilder private var nowPoint: some ChartContent {
        let at = info.isStale ? info.readAt ?? info.now : info.now
        PointMark(x: .value("t", at), y: .value("v", info.remaining)).foregroundStyle(line.opacity(0.28)).symbolSize(520)
        PointMark(x: .value("t", at), y: .value("v", info.remaining)).foregroundStyle(.white).symbolSize(190)
        PointMark(x: .value("t", at), y: .value("v", info.remaining)).foregroundStyle(line).symbolSize(100)
            .annotation(position: info.elapsed > 0.8 ? .leading : .trailing, spacing: 12) {
                Text(info.isStale ? tr("Dernier relevé", "Last reading") : tr("Maintenant", "Now")).font(.caption.weight(.semibold))
                    .foregroundStyle(EmberTokens.Colors.ink)
            }
    }

    @ChartContentBuilder private var hovered: some ChartContent {
        if let h = hover.date, let s = hoverSample(h) {
            RuleMark(x: .value("t", s.t)).foregroundStyle(EmberTokens.Colors.ink.opacity(0.35))
                .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) { tip(s) }
            PointMark(x: .value("t", s.t), y: .value("v", s.v)).foregroundStyle(EmberTokens.Colors.ink).symbolSize(36)
        }
    }

    private func tip(_ s: HS) -> HoverTip {
        HoverTip(lines: [(s.future ? tr("Prévu", "Forecast") : tr("Restant", "Left"), decimal(s.v) + Lang.percent),
                         (tr("Attendu", "On pace"), decimal(s.pace) + Lang.percent),
                         (tr("Écart", "Gap"), decimal(s.v - s.pace, signed: true) + " pts")],
                 title: s.t.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Lang.locale)) + (s.future ? " · projection" : ""))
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
