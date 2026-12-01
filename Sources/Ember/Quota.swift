import Foundation

/// One observation of a quota window (percent used) at a point in time.
struct QuotaSample: Codable, Hashable, Sendable {
    var provider: String
    var label: String  // "5 h", "7 j", "30 j"
    var t: Double  // unix seconds
    var used: Double
    var resets: Double  // unix seconds
    var src: String

    var key: String { "\(provider)|\(label)|\(Int(t))" }
}

extension QuotaWindow {
    var windowMinutes: Int { QuotaMath.minutes(label) }

    var title: String {
        switch label {
        case "5 h": "Session 5 h"
        case "7 j": "Hebdomadaire"
        default: "Fenêtre \(label)"
        }
    }
}

enum QuotaMath {
    static func minutes(_ label: String) -> Int {
        let p = label.split(separator: " ")
        guard p.count == 2, let n = Int(p[0]) else { return 0 }
        return p[1] == "h" ? n * 60 : n * 1440
    }
    static func label(minutes m: Int) -> String { m >= 1440 ? "\(m / 1440) j" : "\(m / 60) h" }

    /// Two reset times this close (seconds) belong to the same window: each reading gives a slightly different one.
    static let resetTolerance = 600.0

    /// When time alone will next change what is shown: a window ends or a reading becomes old.
    static func nextChange(_ infos: [QuotaInfo], estimate: SessionEstimate?, now: Date) -> Date? {
        (infos.flatMap { [$0.q.resetsAt, $0.staleAt] } + [estimate?.resetsAt])
            .compactMap { $0 }.filter { $0 >= now }.min()
    }
}

/// A quota notification to send.
struct QuotaAlert: Equatable {
    /// Also how the alert is remembered: "<window id>@<reset, in minutes>", plus "!" when the limit is reached.
    let id: String
    let q: QuotaWindow
    let exhausted: Bool

    /// The alerts to send now, and the updated list of those already sent. Each window alerts at most once
    /// for the threshold (`threshold` % left, 0 = off) and once for the limit (`full`).
    static func due(_ quotas: [QuotaWindow], sent: [String], threshold: Int, full: Bool,
                    now: Date) -> (alerts: [QuotaAlert], sent: [String]) {
        let t = now.timeIntervalSince1970
        // Alerts are forgotten once their window is over, never before: a weekly one must outlive many 5 h ones.
        var sent = sent.filter { (parse($0)?.reset ?? 0) + QuotaMath.resetTolerance > t }
        var alerts: [QuotaAlert] = []
        for q in quotas {
            guard let reset = q.resetsAt?.timeIntervalSince1970, reset > t else { continue }
            let left = 100 - q.usedPercent, exhausted = left <= 0.5
            guard exhausted ? full : threshold > 0 && left <= Double(threshold) else { continue }
            let known = sent.compactMap(parse).contains {
                $0.window == q.id && $0.exhausted == exhausted && abs($0.reset - reset) < QuotaMath.resetTolerance
            }
            guard !known else { continue }
            let id = q.id + "@" + String(Int(reset / 60)) + (exhausted ? "!" : "")
            sent.append(id)
            alerts.append(QuotaAlert(id: id, q: q, exhausted: exhausted))
        }
        return (alerts, sent)
    }

    private static func parse(_ id: String) -> (window: String, reset: Double, exhausted: Bool)? {
        let exhausted = id.hasSuffix("!")
        let parts = id.dropLast(exhausted ? 1 : 0).split(separator: "@")
        guard parts.count == 2, let minutes = Double(parts[1]) else { return nil }
        return (String(parts[0]), minutes * 60, exhausted)
    }
}

/// Derived numbers for one quota window: pace, margin and projection.
struct QuotaInfo {
    let q: QuotaWindow
    let samples: [QuotaSample]
    /// Age (seconds) past which a live reading no longer describes the current level.
    var staleAfter = 1800.0
    var now = Date()

    /// Time of the last real reading; reconstructed points are not readings.
    var readAt: Date? {
        samples.filter { $0.src != "reconstitué" && $0.t <= now.timeIntervalSince1970 }.map(\.t).max()
            .map { Date(timeIntervalSince1970: $0) }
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
}

/// Claude's 5 h session when no reading covers it: either none has been opened since the last reading,
/// or its level is estimated from the Claude Code spend recorded on this Mac. Display only:
/// it never feeds the alerts, the menu bar or the quota history.
struct SessionEstimate: Equatable {
    /// nil when there are too few past readings to convert spend into a percentage.
    var used: Double?
    /// nil when no session is open.
    var resetsAt: Date?

    static let label = "5 h"
    static let note = "Estimation d'après la dépense Claude Code de ce Mac. L'usage sur d'autres appareils ou sur claude.ai n'est pas compté."

    /// The window this estimate stands in for.
    var window: QuotaWindow {
        QuotaWindow(provider: "claude", label: Self.label, usedPercent: used ?? 0, resetsAt: resetsAt, source: "")
    }
    /// With no open session there is nothing to estimate: the next message starts a full one.
    var isEstimated: Bool { resetsAt != nil }
    var left: Double? { used.map { max(0, 100 - $0) } }
    var resetLabel: String { isEstimated ? resetText(resetsAt) : "aucune session ouverte" }
    private static let span = 5 * 3600.0
    /// Sessions start at their first message, rounded down to 10 min.
    private static let grid = 600.0

    /// `samples`: the Claude quota history. `costs`: Claude Code spend, sorted by time.
    /// Returns nil when Claude never reported a 5 h window (nothing to anchor the estimate on).
    static func make(samples: [QuotaSample], costs: [(ts: Double, cost: Double)], now: Double) -> SessionEstimate? {
        let real = samples.filter { $0.provider == "claude" && $0.src == "live" }
        guard !costs.isEmpty, let last = real.filter({ $0.label == label }).max(by: { $0.t < $1.t }) else { return nil }
        // A later weekly reading without its 5 h counterpart means that no session was open at that time.
        let idle = real.filter { $0.label != label && $0.t > last.t }.map(\.t).max() ?? 0

        var end = max(last.resets, idle), start = end, spent = 0.0
        for c in costs where c.ts >= max(last.resets, idle) && c.ts <= now {
            if start == end || c.ts >= end {
                // The previous session is over: this message opens a new one.
                start = max((c.ts / grid).rounded(.down) * grid, end)
                end = start + span
                spent = 0
            }
            spent += c.cost
        }
        guard start < end, end > now else { return SessionEstimate(used: 0, resetsAt: nil) }
        return SessionEstimate(used: costPerPoint(real, costs).map { min(100, spent / $0) },
                               resetsAt: Date(timeIntervalSince1970: end))
    }

    /// Median spend per quota point over the last 10 usable sessions. Very low readings are skipped:
    /// the API rounds to whole points, so they are too coarse.
    private static func costPerPoint(_ real: [QuotaSample], _ costs: [(ts: Double, cost: Double)]) -> Double? {
        let sessions = Dictionary(grouping: real.filter { $0.label == label }) { Int(($0.resets / grid).rounded()) }
        let ratios = sessions.sorted { $0.key > $1.key }.lazy.compactMap { _, s -> Double? in
            guard let last = s.max(by: { $0.t < $1.t }), last.used >= 5, last.used < 100 else { return nil }
            let spent = costs.reduce(0) { $1.ts >= last.resets - span && $1.ts <= last.t ? $0 + $1.cost : $0 }
            return spent > 0 ? spent / last.used : nil
        }.prefix(10).sorted()
        return ratios.count >= 3 ? ratios[ratios.count / 2] : nil
    }
}

/// The quota history file. Writes happen in the background, one at a time and in order:
/// an older version can never replace a newer one.
final class QuotaDisk: Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "ember.quota-history", qos: .utility)

    init(url: URL = URL(fileURLWithPath: Paths.support + "/quota-history.json")) { self.url = url }

    func load() -> [QuotaSample] {
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([QuotaSample].self, from: d) else { return [] }
        return s
    }
    func save(_ s: [QuotaSample]) {
        queue.async { [url] in
            if let d = try? JSONEncoder().encode(s) { try? d.write(to: url, options: .atomic) }
        }
    }
    /// Returns once every write asked so far is done.
    func wait() { queue.sync {} }
}
