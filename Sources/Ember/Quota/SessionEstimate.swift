import Foundation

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
