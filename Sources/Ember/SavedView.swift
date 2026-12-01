import Foundation

/// The page and the period of the dashboard, kept for the next launch. The filters, and a day picked in the calendar, are not.
struct SavedView: Codable, Equatable {
    static let key = "dashboard"

    var page = "overview"
    /// `Range.key`, never the text shown on screen, which can change.
    var range = Range.all.key
    /// Days of a custom period only.
    var from: String?
    var to: String?

    init(page: String?, period: Period) {
        self.page = page ?? "overview"
        range = period.range.key
        if period.range == .custom { (from, to) = period.days() }
    }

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
        if asked == "sources" { return asked }
        guard !hidden.contains(asked), let p = providers.first(where: { $0.id == asked }) else { return "overview" }
        return !loaded || p.status != .notInstalled || quotas.contains(asked) ? asked : "overview"
    }
}
