import Foundation

/// What a page or an export covers. Days are local and both ends are included; nil means everything.
struct UsageFilter: Hashable, Sendable {
    var from: String?
    var to: String?
    var provider: String?
    var model: String?
    /// Key of the project, never its name: two folders can share a name.
    var project: String?

    func contains(_ r: UsageRecord) -> Bool {
        (from == nil || r.day >= from!) && (to == nil || r.day <= to!)
            && (provider == nil || r.provider == provider)
            && (model == nil || r.model == model)
            && (project == nil || r.projectKey == project)
    }
}

/// A period to show: a ready-made one, or two dates picked by the user, in any order.
struct Period: Equatable {
    var range: Range = .all
    var from = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    var to = Date()

    func days(now: Date = Date()) -> (from: String?, to: String?) {
        if range == .custom { return (Day.string(min(from, to)), Day.string(max(from, to))) }
        return (range.days.map { Day.string(Calendar.current.date(byAdding: .day, value: 1 - $0, to: now) ?? now) }, nil)
    }

    func filter(provider: String? = nil, model: String? = nil, project: String? = nil) -> UsageFilter {
        let d = days()
        return UsageFilter(from: d.from, to: d.to, provider: provider, model: model, project: project)
    }

    /// The day shown alone between two identical dates, if any.
    var onlyDay: String? {
        let d = days()
        return range == .custom && d.from == d.to ? d.from : nil
    }
}

enum Range: String, CaseIterable, Identifiable {
    case today = "Aujourd'hui", week = "7 jours", month = "30 jours", all = "Tout", custom = "Dates…"
    var id: String { rawValue }
    /// Name shown on screen, in the app's language.
    var title: String {
        switch self {
        case .today: tr("Aujourd'hui", "Today"); case .week: tr("7 jours", "7 days"); case .month: tr("30 jours", "30 days")
        case .all: tr("Tout", "All"); case .custom: tr("Dates…", "Dates…")
        }
    }
    /// Name used in the preferences.
    var key: String {
        switch self { case .today: "today"; case .week: "week"; case .month: "month"; case .all: "all"; case .custom: "custom" }
    }
    var days: Int? {
        switch self { case .today: 1; case .week: 7; case .month: 30; case .all, .custom: nil }
    }
}

extension Range {
    /// Name on the period buttons, short enough for the toolbar.
    var short: String {
        switch self {
        case .today: tr("Jour", "Day"); case .week: tr("7 j", "7 d"); case .month: tr("30 j", "30 d")
        case .all: tr("Tout", "All"); case .custom: tr("Dates…", "Dates…")
        }
    }
}

extension Period {
    /// Words for the period in the head of a page.
    var heroName: String {
        if onlyDay != nil { return tr("jour choisi", "chosen day") }
        return range == .custom ? tr("dates choisies", "chosen dates") : range.title
    }
}
