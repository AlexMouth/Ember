import SwiftUI

/// Mutes the alerts for a while, without touching their settings.
/// Alerts due during the pause are dropped, so none pile up when it ends; the weekly and monthly summaries
/// only wait for its end.
enum AlertPause: String, CaseIterable, Identifiable {
    case hour, threeHours, tomorrow
    var id: String { rawValue }

    /// The pause ends at this hour the next morning.
    static let morning = 8

    var title: String {
        switch self {
        case .hour: tr("Pendant 1 heure", "For 1 hour")
        case .threeHours: tr("Pendant 3 heures", "For 3 hours")
        case .tomorrow: tr("Jusqu'à demain matin", "Until tomorrow morning")
        }
    }

    func end(now: Date = Date(), calendar cal: Calendar = .current) -> Date {
        switch self {
        case .hour: return now.addingTimeInterval(3600)
        case .threeHours: return now.addingTimeInterval(3 * 3600)
        case .tomorrow:
            let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
            return cal.date(bySettingHour: Self.morning, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }

    /// Summaries are kept for after the pause: they would be lost otherwise.
    nonisolated static func waits(_ id: String) -> Bool { id.hasPrefix("week ") || id.hasPrefix("month ") || id.hasPrefix("renew ") }
}

extension Store {
    func pausedUntil(now: Date = Date()) -> Date? {
        alertsPausedUntil > now.timeIntervalSince1970 ? Date(timeIntervalSince1970: alertsPausedUntil) : nil
    }

    func pauseAlerts(_ p: AlertPause?, now: Date = Date()) {
        alertsPausedUntil = p?.end(now: now).timeIntervalSince1970 ?? 0
        objectWillChange.send()
    }

    var pauseText: String {
        guard let end = pausedUntil() else { return "" }
        let style = Calendar.current.isDateInToday(end) ? Date.FormatStyle(date: .omitted, time: .shortened, locale: Lang.locale)
                                                         : Date.FormatStyle(locale: Lang.locale).weekday(.wide).hour().minute()
        return tr("Alertes en pause jusqu'à \(end.formatted(style))", "Alerts paused until \(end.formatted(style))")
    }
}

/// Menu to pause the alerts, or resume them.
struct PauseMenu: View {
    @EnvironmentObject var store: Store
    var compact = false

    var body: some View {
        let paused = store.pausedUntil() != nil
        Menu {
            if paused {
                Button(tr("Reprendre les alertes", "Resume alerts")) { store.pauseAlerts(nil) }
                Divider()
            }
            ForEach(AlertPause.allCases) { p in Button(p.title) { store.pauseAlerts(p) } }
        } label: {
            if compact {
                Image(systemName: paused ? "bell.slash.fill" : "bell")
            } else {
                Text(paused ? tr("Modifier", "Change") : tr("Mettre en pause", "Pause"))
            }
        }
        .menuIndicator(compact ? .hidden : .visible)
        .fixedSize()
        .help(paused ? store.pauseText : tr("Mettre les alertes en pause", "Pause the alerts"))
        .accessibilityLabel(paused ? store.pauseText : tr("Mettre les alertes en pause", "Pause the alerts"))
    }
}
