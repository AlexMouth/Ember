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
    /// Seconds a reading is kept.
    static let kept = 35 * 86_400.0
}

extension QuotaWindow {
    var windowMinutes: Int { QuotaMath.minutes(label) }
    /// The model a weekly window is limited to ("7 j Opus" → "Opus"), nil for a window shared by all models.
    var scope: String? {
        let p = label.split(separator: " ", maxSplits: 2)
        return p.count == 3 && p[1] == "j" ? String(p[2]) : nil
    }

    var title: String {
        switch label {
        case "5 h": tr("Session 5 h", "5 h session")
        case "7 j": tr("Hebdomadaire", "Weekly")
        default: scope.map { tr("Hebdomadaire · \($0)", "Weekly · \($0)") }
            ?? tr("Fenêtre \(label)", "\(label.replacingOccurrences(of: " j", with: " d")) window")
        }
    }
}

enum QuotaMath {
    static func minutes(_ label: String) -> Int {
        let p = label.split(separator: " ")
        // "7 j Opus": a window limited to one model has the same length as "7 j".
        guard p.count >= 2, let n = Int(p[0]) else { return 0 }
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
    /// The raw value ends the identifier of the alert.
    enum Kind: String, CaseIterable {
        case low = "", full = "!", runOut = "~", back = "?"
    }

    /// The alerts the user wants. `threshold`: % left, 0 = off.
    struct Wanted {
        var threshold = 0, full = false, runOut = false, back = false
        var any: Bool { threshold > 0 || full || runOut || back }
    }

    /// Also how the alert is remembered: "<window id>@<reset, in minutes>", then the kind.
    /// `back` uses "<provider>|<label>" instead, as its window may be gone, and is remembered while it
    /// waits for the window to be available again.
    let id: String
    let q: QuotaWindow
    let kind: Kind
    /// When the quota should be used up (`runOut` only).
    var runsOutAt: Date?

    /// A quota back for longer than this is no longer news.
    static let backFor = 12 * 3600.0

    /// The alerts to send now, and the updated list of those sent or waiting. Each window alerts at most once
    /// of each kind.
    static func due(_ infos: [QuotaInfo], sent: [String], wanted: Wanted,
                    now: Date) -> (alerts: [QuotaAlert], sent: [String]) {
        let t = now.timeIntervalSince1970
        // Alerts are forgotten once their window is over, never before: a weekly one must outlive many 5 h ones.
        var sent = sent.filter {
            guard let p = parse($0) else { return false }
            return p.kind == .back ? wanted.back : p.reset + QuotaMath.resetTolerance > t
        }
        var alerts: [QuotaAlert] = []
        let open = infos.filter { ($0.q.resetsAt?.timeIntervalSince1970 ?? 0) > t }

        for id in sent {
            guard let p = parse(id), p.kind == .back, let q = p.backWindow else { continue }
            let same = open.first { $0.q.id == q.id }
            let sameReset = same.map { abs($0.end.timeIntervalSince1970 - p.reset) < QuotaMath.resetTolerance } ?? false
            // A point or two less is only rounding, not an early reset.
            if sameReset ? same!.remaining < 5 : same == nil && p.reset > t { continue }
            // Still blocked by another window, which says when it is over; or already told by this check; or too late.
            if open.contains(where: { $0.q.provider == q.provider && $0.isExhausted })
                || alerts.contains(where: { $0.q.provider == q.provider }) || t > p.reset + backFor {
                sent.removeAll { $0 == id }
            } else {
                alerts.append(QuotaAlert(id: id, q: q, kind: .back))
            }
        }

        for info in open {
            let q = info.q, reset = info.end.timeIntervalSince1970
            func add(_ kind: Kind) -> String? {
                let window = kind == .back ? q.provider + "|" + q.label : q.id
                let known = sent.compactMap(parse).contains {
                    $0.window == window && $0.kind == kind && abs($0.reset - reset) < QuotaMath.resetTolerance
                }
                guard !known else { return nil }
                let id = window + "@" + String(Int(reset / 60)) + kind.rawValue
                sent.append(id)
                return id
            }
            if info.isExhausted {
                if wanted.back { _ = add(.back) }  // sent later
                if wanted.full, let id = add(.full) { alerts.append(QuotaAlert(id: id, q: q, kind: .full)) }
            } else if wanted.threshold > 0 && info.remaining <= Double(wanted.threshold) {
                if let id = add(.low) { alerts.append(QuotaAlert(id: id, q: q, kind: .low)) }
            } else if wanted.runOut, let at = info.runsOutAt, info.elapsed >= 0.2, q.usedPercent >= 20 {
                // Earlier in the window, a short burst of work would be enough to trigger it.
                if let id = add(.runOut) { alerts.append(QuotaAlert(id: id, q: q, kind: .runOut, runsOutAt: at)) }
            }
        }
        return (alerts, sent)
    }

    struct Parsed {
        var window: String, reset: Double, kind: Kind
        /// The window a `back` alert waits for.
        var backWindow: QuotaWindow? {
            let p = window.split(separator: "|")
            return p.count == 2 ? QuotaWindow(provider: String(p[0]), label: String(p[1]), usedPercent: 0, source: "") : nil
        }
    }

    static func parse(_ id: String) -> Parsed? {
        let kind = Kind.allCases.first { $0 != .low && id.hasSuffix($0.rawValue) } ?? .low
        let parts = id.dropLast(kind.rawValue.count).split(separator: "@")
        guard parts.count == 2, let minutes = Double(parts[1]) else { return nil }
        return Parsed(window: String(parts[0]), reset: minutes * 60, kind: kind)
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

    /// The series, plus a point wherever it crosses the even pace between two readings:
    /// without it, the areas ahead of and behind the pace overlap there.
    var seriesAndCrossings: [(Date, Double)] {
        var out: [(Date, Double)] = []
        for p in series {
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

/// Claude's 5 h session when no reading covers it: either none has been opened since the last reading,
/// or its level is estimated from the Claude Code spend recorded on this Mac. Display only:
/// it never feeds the alerts, the menu bar or the quota history.
struct SessionEstimate: Equatable {
    /// nil when there are too few past readings to convert spend into a percentage.
    var used: Double?
    /// nil when no session is open.
    var resetsAt: Date?

    static let label = "5 h"
    static var note: String { tr("Estimation d'après la dépense Claude Code de ce Mac. L'usage sur d'autres appareils ou sur claude.ai n'est pas compté.", "Estimate based on this Mac's Claude Code spend. Usage on other devices or on claude.ai isn't counted.") }

    /// The window this estimate stands in for.
    var window: QuotaWindow {
        QuotaWindow(provider: "claude", label: Self.label, usedPercent: used ?? 0, resetsAt: resetsAt, source: "")
    }
    /// With no open session there is nothing to estimate: the next message starts a full one.
    var isEstimated: Bool { resetsAt != nil }
    var left: Double? { used.map { max(0, 100 - $0) } }
    var resetLabel: String { isEstimated ? resetText(resetsAt) : tr("aucune session ouverte", "no open session") }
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
/// an older version can never replace a newer one. The readings cannot be rebuilt, so a file that cannot be
/// read is never overwritten, and one that cannot be decoded is set aside.
final class QuotaDisk: Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "ember.quota-history", qos: .utility)
    private static let unreadablePrefix = "quota-history-illisible-"

    init(url: URL = URL(fileURLWithPath: Paths.support + "/quota-history.json")) { self.url = url }

    func load() -> [QuotaSample] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([QuotaSample].self, from: $0) } ?? []
    }

    /// Merges with the file first: it may hold readings that could not be loaded at launch. `done` receives
    /// what is now on disk, or nil if the write failed.
    func save(_ new: [QuotaSample], now: Date = Date(), done: (@Sendable ([QuotaSample]?) -> Void)? = nil) {
        queue.async { [self] in
            let saved = try? write(new, now: now)
            done?(saved)
        }
    }

    private func write(_ new: [QuotaSample], now: Date) throws -> [QuotaSample] {
        var all: [String: QuotaSample] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            if let old = try? JSONDecoder().decode([QuotaSample].self, from: data) {
                let cutoff = now.timeIntervalSince1970 - QuotaSample.kept
                for x in old where x.t >= cutoff { all[x.key] = x }
            } else {
                try FileManager.default.setAside(url, prefix: Self.unreadablePrefix)
            }
        }
        for x in new { all[x.key] = x }
        let merged = Array(all.values)
        try JSONEncoder().encode(merged).write(to: url, options: .atomic)
        return merged
    }

    /// Returns once every write asked so far is done.
    func wait() { queue.sync {} }

    /// Every file `reset` would erase.
    var files: [URL] { [url] + FileManager.default.setAside(nextTo: url, prefix: Self.unreadablePrefix) }

    /// Erases the files with `remove`, after the writes already asked. `cleared` is false while the history
    /// itself is still on disk, `ok` while any file is.
    func reset(remove: (URL) throws -> Void) -> (ok: Bool, cleared: Bool) {
        queue.sync {
            var ok = true, cleared = true
            for file in files where FileManager.default.fileExists(atPath: file.path) {
                do { try remove(file) } catch { ok = false; if file == url { cleared = false } }
            }
            return (ok, cleared)
        }
    }
}

extension FileManager {
    /// Renames a file that cannot be decoded, so it is neither lost nor overwritten.
    func setAside(_ url: URL, prefix: String) throws {
        let name = prefix + "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json"
        try moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
    }

    /// The files set aside next to `url`.
    func setAside(nextTo url: URL, prefix: String) -> [URL] {
        let dir = url.deletingLastPathComponent()
        return ((try? contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted()
            .map { dir.appendingPathComponent($0) }
    }
}
