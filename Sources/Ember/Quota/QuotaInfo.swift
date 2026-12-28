import Foundation

/// Derived numbers for one quota window: pace, margin and projection.
struct QuotaInfo {
    let q: QuotaWindow
    let samples: [QuotaSample]
    /// Age (seconds) past which a live reading no longer describes the current level.
    var staleAfter = 1800.0
    var now = Date()

    /// Time of the last real reading; reconstructed points are not readings.
    var readAt: Date? {
        let limit = now.timeIntervalSince1970
        var last: Double?
        for x in samples where x.t <= limit && x.t > last ?? -.infinity && x.src != "reconstitué" { last = x.t }
        return last.map { Date(timeIntervalSince1970: $0) }
    }
    /// Only live readings go stale: a local log stays current as long as its tool is not used.
    var staleAt: Date? { q.source == "live" ? readAt?.addingTimeInterval(staleAfter) : nil }
    var isStale: Bool { staleAt.map { now > $0 } ?? false }

    var end: Date { q.resetsAt ?? now }
    var start: Date { end.addingTimeInterval(-Double(q.windowMinutes) * 60) }
    var remaining: Double { max(0, 100 - q.usedPercent) }
    var elapsed: Double {
        let span = end.timeIntervalSince(start)
        return span > 0 ? min(1, max(0, now.timeIntervalSince(start) / span)) : 0
    }
    var expectedRemaining: Double { 100 * (1 - elapsed) }
    /// Points of quota left beyond an even burn down to the reset.
    var ahead: Double { remaining - expectedRemaining }
    /// Remaining % at reset if the burn rate so far continues. Unknown when the reading is stale.
    var projected: Double? { !isStale && elapsed > 0.02 ? 100 - q.usedPercent / elapsed : nil }
    var willRunOut: Bool { (projected ?? 1) < 0 }
    /// When nothing will be left at the rate so far, if that is before the reset.
    var runsOutAt: Date? {
        willRunOut ? start.addingTimeInterval(now.timeIntervalSince(start) * 100 / q.usedPercent) : nil
    }
    var isExhausted: Bool { remaining <= 0.5 }

    func pace(at d: Date) -> Double {
        let span = end.timeIntervalSince(start)
        return span > 0 ? 100 * (1 - d.timeIntervalSince(start) / span) : 0
    }

    /// Remaining-% series for this window instance, starting at 100 % and ending now
    /// (or at the last reading when it is stale: the level since then is unknown).
    var series: [(Date, Double)] {
        let s = start.timeIntervalSince1970, e = end.timeIntervalSince1970
        var pts: [(Date, Double)] = [(start, 100)]
        for x in samples.sorted(by: { $0.t < $1.t }) where x.t >= s && x.t <= e && x.t <= now.timeIntervalSince1970 {
            pts.append((Date(timeIntervalSince1970: x.t), max(0, 100 - x.used)))
        }
        if !isStale { pts.append((now, remaining)) }
        return pts
    }

    /// The series without the points in the middle of a flat stretch: the same line with far fewer points to draw.
    /// A week holds thousands of readings, most of them equal to the one before.
    var outline: [(Date, Double)] {
        let all = series
        return all.indices.filter { i in
            i == 0 || i == all.count - 1 || all[i].1 != all[i - 1].1 || all[i].1 != all[i + 1].1
        }.map { all[$0] }
    }

    /// The outline, plus a point wherever it crosses the even pace between two readings:
    /// without it, the areas ahead of and behind the pace overlap there.
    var seriesAndCrossings: [(Date, Double)] {
        var out: [(Date, Double)] = []
        for p in outline {
            if let last = out.last {
                let before = last.1 - pace(at: last.0), after = p.1 - pace(at: p.0)
                if before * after < 0 {
                    let t = last.0.addingTimeInterval(p.0.timeIntervalSince(last.0) * before / (before - after))
                    out.append((t, pace(at: t)))
                }
            }
            out.append(p)
        }
        return out
    }
}
