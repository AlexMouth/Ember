import Foundation

/// Which AIs the popover shows: the most critical one large, a few compact lines, the rest behind "…".
struct PopoverQuotas: Equatable {
    /// Hero included.
    static let maxVisible = 3
    var hero: String?
    var lines: [String] = []
    var hidden: [String] = []

    /// `levels` holds, per AI, the used percentage of its tightest window; nil when no level is known.
    /// Most used first; at the same level the AI chosen for the menu bar wins, then the alphabet.
    init(levels: [String: Double?], preferred: String) {
        let ids = levels.keys.sorted { a, b in
            let ua = levels[a].flatMap { $0 } ?? -1, ub = levels[b].flatMap { $0 } ?? -1
            if ua != ub { return ua > ub }
            if (a == preferred) != (b == preferred) { return a == preferred }
            return a < b
        }
        hero = ids.first
        lines = Array(ids.dropFirst().prefix(Self.maxVisible - 1))
        hidden = Array(ids.dropFirst(Self.maxVisible))
    }
}

/// One quota window as the popover shows it. `used` is nil when the level is unknown.
struct QuotaRow: Identifiable {
    let id: String
    let title: String
    var used: Double?
    let reset: String
    var estimated = false
    var left: Double? { used.map { max(0, 100 - $0) } }
    var leftText: String { left.map { (estimated ? "≈ " : "") + String(format: "%.0f", $0) } ?? "—" }
    var percentText: String { left == nil ? "—" : leftText + Lang.percent }
    /// Spoken by VoiceOver: level, whether it is a guess, reset.
    var spoken: String {
        (left.map { String(format: tr("%.0f %% restants", "%.0f%% left"), $0) } ?? tr("niveau inconnu", "unknown level"))
            + (estimated && left != nil ? tr(" (estimation), ", " (estimate), ") : ", ") + reset
    }

    /// The window that runs out first.
    static func tightest(_ rows: [QuotaRow]) -> QuotaRow? {
        rows.filter { $0.used != nil }.max { $0.used! < $1.used! }
    }
}

extension Store {
    /// Quota windows of one AI, shortest first, with the estimated Claude session when there is one.
    func quotaRows(_ pid: String) -> [QuotaRow] {
        let real = quotas(for: pid).sorted { ($0.windowMinutes, $0.label) < ($1.windowMinutes, $1.label) }
            .map { QuotaRow(id: $0.id, title: $0.title, used: $0.usedPercent, reset: resetText($0.resetsAt)) }
        guard pid == "claude", let e = sessionEstimate else { return real }
        return [QuotaRow(id: e.window.id, title: e.window.title, used: e.used, reset: e.resetLabel, estimated: e.isEstimated)] + real
    }

    /// Every AI with a quota, ranked for the popover.
    var popoverQuotas: PopoverQuotas {
        let ids = Set(quotas.map(\.provider))
        return PopoverQuotas(levels: Dictionary(uniqueKeysWithValues: ids.map { ($0, QuotaRow.tightest(quotaRows($0))?.used) }), preferred: menuProvider)
    }
}
