import Charts
import SwiftUI

struct QuotaChart: View {
    let info: QuotaInfo
    var height: CGFloat = 160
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

    /// "empty HH:MM" above the red point, drawn over the chart so no line crosses it.
    @ViewBuilder private func emptyLabel(_ proxy: ChartProxy) -> some View {
        if let e = projEnd, e.1 <= 0, e.0 < info.end, let frame = proxy.plotFrame {
            GeometryReader { geo in
                let plot = geo[frame]
                if let x = proxy.position(forX: e.0) {
                    Text(tr("vide ", "empty ") + quotaTime(e.0, week: info.isWeek))
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(EmberTokens.Colors.danger)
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
                    .foregroundStyle(EmberTokens.Colors.success.opacity(0.28))
                AreaMark(x: .value("t", p.t), yStart: .value("a", min(p.v, p.pace)), yEnd: .value("b", p.pace), series: .value("s", "behind"))
                    .foregroundStyle(EmberTokens.Colors.danger.opacity(0.25))
            }
            LineMark(x: .value("t", info.start), y: .value("v", 100), series: .value("s", "pace"))
                .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            LineMark(x: .value("t", info.end), y: .value("v", 0), series: .value("s", "pace"))
                .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            ForEach(points(info.outline)) { p in
                LineMark(x: .value("t", p.t), y: .value("v", p.v), series: .value("s", "actual"))
                    .foregroundStyle(EmberTokens.Colors.accent).lineStyle(StrokeStyle(lineWidth: 2))
            }
            if let e = projEnd {
                // Between the forecast and the even pace: red while it falls behind, green while it stays ahead.
                let behind = e.1 < info.pace(at: e.0)
                ForEach(Array([(info.now, info.remaining), e].enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("t", p.0), yStart: .value("a", min(p.1, info.pace(at: p.0))), yEnd: .value("b", max(p.1, info.pace(at: p.0))),
                             series: .value("s", "forecast"))
                        .foregroundStyle((behind ? EmberTokens.Colors.danger : EmberTokens.Colors.success).opacity(0.13))
                }
                LineMark(x: .value("t", info.now), y: .value("v", info.remaining), series: .value("s", "proj"))
                    .foregroundStyle(EmberTokens.Colors.accent.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                LineMark(x: .value("t", e.0), y: .value("v", e.1), series: .value("s", "proj"))
                    .foregroundStyle(EmberTokens.Colors.accent.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            if let e = projEnd, e.1 <= 0, e.0 < info.end {
                PointMark(x: .value("t", e.0), y: .value("v", 0)).foregroundStyle(EmberTokens.Colors.danger).symbolSize(40)
            }
            RuleMark(x: .value("now", info.now)).foregroundStyle(EmberTokens.Colors.accent.opacity(0.45))
                .annotation(position: .top, alignment: .center, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    Text(tr("Maintenant", "Now")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
            PointMark(x: .value("t", info.isStale ? info.readAt ?? info.now : info.now), y: .value("v", info.remaining)).foregroundStyle(EmberTokens.Colors.accent).symbolSize(40)
            if let h = hover.date, let s = hoverSample(h) {
                RuleMark(x: .value("t", s.t)).foregroundStyle(Color.primary.opacity(0.35))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        HoverTip(lines: [(s.future ? tr("Prévu", "Forecast") : tr("Restant", "Left"), decimal(s.v) + Lang.percent),
                                         (tr("Attendu", "On pace"), decimal(s.pace) + Lang.percent),
                                         (tr("Écart", "Gap"), decimal(s.v - s.pace, signed: true) + " pts")],
                                 title: s.t.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Lang.locale)) + (s.future ? " · projection" : ""))
                    }
                PointMark(x: .value("t", s.t), y: .value("v", s.v)).foregroundStyle(s.future ? EmberTokens.Colors.accent.opacity(0.8) : Color.primary).symbolSize(36)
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
