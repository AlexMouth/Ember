import Foundation

/// What the menu-bar item shows. The real item and its preview in the settings both draw this,
/// so the text, the color and the gauge always describe the same quota window.
struct MenuBarState: Equatable {
    var text = ""
    /// Flame color (see `AppDelegate.alertLevel`), nil for the menu bar's own color.
    var level: Int?
    /// Remaining quota in 5 % steps (0...20), nil without a gauge: the icon is only redrawn when it would visibly change.
    var step: Int?
    /// The color or gauge comes from an old reading.
    var dimmed = false
    /// Size of the flame by today's spend (see `heat(today:usual:)`), nil for the usual flame.
    var heat: Int?
    /// Tooltip, and what VoiceOver reads.
    var description = "Ember"

    var gauge: Double? { step.map { Double($0) / 20 } }

    /// The flame grows with today's spend, next to a usual day: 0 = nothing yet (embers), 1 = a calm day
    /// (under half a usual day), 2 = a usual day, 3 = a busy day (from 1.5×), 4 = an unusual day (from 3×).
    /// Without a usual day yet, any spend is a usual day.
    static func heat(today: Double, usual: Double?) -> Int {
        guard today >= 0.01 else { return 0 }
        guard let usual, usual > 0 else { return 2 }
        let r = today / usual
        return r < 0.5 ? 1 : r < 1.5 ? 2 : r < UnusualDay.factor ? 3 : 4
    }

    /// Flame color from the spend alone, when the quota gives none: orange on a busy day, red on an unusual one.
    static func heatLevel(_ heat: Int) -> Int? { heat >= 4 ? 2 : heat == 3 ? 1 : nil }

    /// The window closest to its limit, the shortest one on a tie (like the popover). Windows that have ended do not count.
    /// An old reading still does: within a window the level only goes up, so it cannot be less critical than that.
    static func tightest(_ infos: [QuotaInfo]) -> QuotaInfo? {
        infos.filter { i in i.q.resetsAt.map { $0 > i.now } ?? true }
            .min { ($0.remaining, $0.q.windowMinutes) < ($1.remaining, $1.q.windowMinutes) }
    }

    /// `mode`: auto | quota | cost | icon. `cost`: today's spend, already formatted.
    /// `heat`: see `heat(today:usual:)`, nil when the flame does not follow the spend.
    static func make(mode: String, tint: Bool, gauge: Bool, provider: String, infos: [QuotaInfo], cost: String,
                     heat: Int? = nil) -> MenuBarState {
        var s = MenuBarState()
        s.heat = heat
        if let heat { s.level = heatLevel(heat) }
        let info = tightest(infos)
        let left = info.map { pct($0.remaining) }
        switch mode {
        case "icon": break
        case "cost": s.text = cost
        default:
            if let info, let left { s.text = "\(info.q.label) · \(left)" + (info.isStale ? " ?" : "") }
            else { s.text = mode == "quota" ? "—" : cost }
        }
        guard let info, let left else { return s }
        // The quota's color comes first: running out of it stops the work, spending more does not.
        if tint { s.level = max(AppDelegate.alertLevel(used: info.q.usedPercent), s.level ?? 0) }
        if gauge { s.step = Int((min(info.remaining, 100) / 5).rounded()) }
        s.dimmed = info.isStale && (tint || gauge)
        s.description = "Ember, \(provider), \(info.q.title) : \(left) de quota restant"
        if info.isStale, let r = info.readAt { s.description += ", " + readingText(r) }
        return s
    }
}
