import Foundation

/// The page, the period, the filters and the order of the sessions, kept for the next launch.
/// A day picked in the calendar and a search are not.
struct SavedView: Codable, Equatable {
    static let key = "dashboard"

    var page = "overview"
    /// `Range.key`, never the text shown on screen, which can change.
    var range = Range.all.key
    /// Days of a custom period only.
    var from: String?
    var to: String?
    /// Filters picked in the rankings. The project is its key. Missing in what older versions kept.
    var model: String?
    var project: String?
    /// `SessionSort.key`.
    var sort: String?

    init(page: String?, period: Period, model: String? = nil, project: String? = nil, sort: SessionSort = .recent) {
        self.page = page ?? "overview"
        range = period.range.key
        if period.range == .custom { (from, to) = period.days() }
        self.model = model
        self.project = project
        self.sort = sort == .recent ? nil : sort.key
    }

    /// The order kept, or the usual one when it is unknown.
    var sessionSort: SessionSort { SessionSort.allCases.first { $0.key == sort } ?? .recent }

    /// nil when nothing is kept, or nothing readable.
    init?(_ defaults: UserDefaults) {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = saved
    }

    func save(_ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    /// The period kept, or the default one when it makes no sense. No date goes past today: the date fields stop there.
    func period(now: Date = Date()) -> Period {
        guard let range = Range.allCases.first(where: { $0.key == range }) else { return Period() }
        guard range == .custom else { return Period(range: range) }
        guard let from = from.flatMap(Day.date), let to = to.flatMap(Day.date) else { return Period() }
        return Period(range: .custom, from: min(from, now), to: min(to, now))
    }

    /// Page to show for the one asked: the overview when it is unknown, hidden, or about an AI that left nothing to show.
    /// Until the first reading ends, an AI no longer installed may still have past usage.
    static func page(_ asked: String?, providers: [ProviderInfo], quotas: Set<String>, hidden: Set<String>, loaded: Bool) -> String {
        guard let asked, asked != "overview" else { return "overview" }
        if asked == "sources" || asked == "compare" || asked == "analyses" { return asked }
        guard !hidden.contains(asked), let p = providers.first(where: { $0.id == asked }) else { return "overview" }
        return !loaded || p.status != .notInstalled || quotas.contains(asked) ? asked : "overview"
    }
}
