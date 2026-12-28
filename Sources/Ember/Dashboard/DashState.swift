import SwiftUI

final class DashState: ObservableObject {
    @Published var period = Period() {
        didSet {
            if picked?.day != period { picked = nil }  // changed by hand: nothing to go back to
            if grouping != nil { grouping = nil }  // days suit a week, not two years
            save()
        }
    }
    /// Filters picked in the rankings. The project is its key.
    @Published var model: String? { didSet { save() } }
    @Published var project: String? { didSet { save() } }
    @Published var sel: String? = "overview" {
        didSet {
            if sel != oldValue { sessions.query = "" }  // a search typed on one agent's page means nothing on another
            save()
        }
    }
    /// Bars of the spend chart: days, weeks or months; nil picks what suits the period.
    @Published var grouping: SpendGrouping?
    @Published var export: ExportOptions?
    /// Conversation asked for from an alert.
    @Published var opened: OpenedSession?
    /// Not published: typing a search only redraws the list.
    let sessions = SessionListState()
    /// ⌘K, not published either.
    let search = QuickSearchState()

    /// Where the page, the period, the filters and the order of the sessions are kept, nil to keep nothing.
    private var defaults: UserDefaults?
    private var saved: SavedView?

    init(defaults: UserDefaults? = nil) {
        if let defaults, let saved = SavedView(defaults) {
            sel = saved.page
            period = saved.period()
            model = saved.model
            project = saved.project
            sessions.sort = saved.sessionSort
            self.saved = saved
        }
        self.defaults = defaults  // last: what was just read is not written back
        sessions.sortChanged = { [weak self] in self?.save() }
    }

    /// A day picked in the calendar is a detour: the period it replaced is the one kept.
    private func save() {
        guard let defaults else { return }
        let now = SavedView(page: sel, period: periodBefore ?? period, model: model, project: project, sort: sessions.sort)
        guard now != saved else { return }
        saved = now
        now.save(defaults)
    }

    /// The day picked in the calendar, and the period it replaced.
    private var picked: (day: Period, before: Period)?

    /// Period to go back to, as long as the day picked in the calendar is shown.
    var periodBefore: Period? { picked?.before }

    /// Shows this day alone or, when it already is, goes back to the period it replaced.
    func pick(_ day: Date) {
        if period.onlyDay == Day.string(day) {
            period = periodBefore ?? Period()
        } else {
            let one = Period(range: .custom, from: day, to: day)
            picked = (one, periodBefore ?? period)
            period = one
        }
    }

    /// The overview of one project, over every date when it has nothing in the period shown.
    func show(project key: String, records: [UsageRecord]) {
        model = nil
        project = key
        sel = "overview"
        let f = filter(provider: nil)
        if !records.contains(where: f.contains) { period = Period() }
    }

    var isFiltered: Bool { model != nil || project != nil }
    /// Agent shown alone, if any.
    var provider: String? { sel == nil || sel == "overview" || sel == "sources" || sel == "compare" || sel == "analyses" ? nil : sel }

    func filter(provider: String?) -> UsageFilter { period.filter(provider: provider, model: model, project: project) }
}
