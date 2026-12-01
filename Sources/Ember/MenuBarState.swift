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
    /// Tooltip, and what VoiceOver reads.
    var description = "Ember"

    var gauge: Double? { step.map { Double($0) / 20 } }

    /// The window closest to its limit, the shortest one on a tie (like the popover). Windows that have ended do not count.
    /// An old reading still does: within a window the level only goes up, so it cannot be less critical than that.
    static func tightest(_ infos: [QuotaInfo]) -> QuotaInfo? {
        infos.filter { i in i.q.resetsAt.map { $0 > i.now } ?? true }
            .min { ($0.remaining, $0.q.windowMinutes) < ($1.remaining, $1.q.windowMinutes) }
    }

    /// `mode`: auto | quota | cost | icon. `cost`: today's spend, already formatted.
    static func make(mode: String, tint: Bool, gauge: Bool, provider: String, infos: [QuotaInfo], cost: String) -> MenuBarState {
        var s = MenuBarState()
        let info = tightest(infos)
        let left = info.map { String(format: "%.0f %%", $0.remaining) }
        switch mode {
        case "icon": break
        case "cost": s.text = cost
        default:
            if let info, let left { s.text = "\(info.q.label) · \(left)" + (info.isStale ? " ?" : "") }
            else { s.text = mode == "quota" ? "—" : cost }
        }
        guard let info, let left else { return s }
        if tint { s.level = AppDelegate.alertLevel(used: info.q.usedPercent) }
        if gauge { s.step = Int((min(info.remaining, 100) / 5).rounded()) }
        s.dimmed = info.isStale && (tint || gauge)
        s.description = "Ember, \(provider), \(info.q.title) : \(left) de quota restant"
        if info.isStale, let r = info.readAt { s.description += ", " + readingText(r) }
        return s
    }
}
