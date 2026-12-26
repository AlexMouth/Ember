import Foundation
import Testing

@testable import Ember

/// Preferences kept in memory: the tests write nothing to the Mac.
final class MemoryDefaults: UserDefaults {
    var values: [String: Any] = [:]
    var writes = 0
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value; writes += 1 }
}

@MainActor @Suite struct SavedViewTests {
    func memory() throws -> MemoryDefaults { try #require(MemoryDefaults(suiteName: "ember-tests-memory")) }

    @Test func thePagePeriodFiltersAndOrderComeBack() throws {
        let d = try memory()
        let ui = DashState(defaults: d)
        #expect(ui.sel == "overview" && ui.period.range == .all && d.writes == 0)
        ui.sel = "claude"; ui.period.range = .week; ui.model = "m"; ui.project = "/a"; ui.sessions.sort = .cost
        #expect(d.writes == 5)
        ui.sel = "claude"; ui.model = "m"; ui.sessions.sort = .cost
        #expect(d.writes == 5)   // nothing new to write
        ui.sessions.query = "abc"
        #expect(d.writes == 5)   // a search is not kept
        let again = DashState(defaults: d)
        #expect(again.sel == "claude" && again.period.range == .week)
        #expect(again.model == "m" && again.project == "/a" && again.sessions.sort == .cost && again.sessions.query.isEmpty)
        #expect(d.writes == 5)   // reading writes nothing back
        ui.model = nil; ui.project = nil; ui.sessions.sort = .recent
        let cleared = DashState(defaults: d)
        #expect(!cleared.isFiltered && cleared.sessions.sort == .recent)
        for range in Range.allCases {
            ui.period.range = range
            #expect(DashState(defaults: d).period.range == range)
        }
    }

    @Test func theDatesComeBack() throws {
        let d = try memory()
        let a = try #require(Day.date("2026-05-09")), b = try #require(Day.date("2026-05-02"))
        DashState(defaults: d).period = Period(range: .custom, from: a, to: b)
        let days = DashState(defaults: d).period.days()
        #expect(days.from == "2026-05-02" && days.to == "2026-05-09")
    }

    @Test func aDayPickedInTheCalendarIsNotKept() throws {
        let d = try memory()
        let ui = DashState(defaults: d)
        ui.period.range = .week
        let a = try #require(Day.date("2026-05-01")), b = try #require(Day.date("2026-05-02"))
        ui.pick(a)
        ui.pick(b)
        ui.sel = "codex"
        #expect(DashState(defaults: d).period.range == .week && DashState(defaults: d).sel == "codex")
        ui.period.range = .month   // picked by hand from there
        #expect(DashState(defaults: d).period.range == .month)
        // The same day chosen with the date fields is kept.
        ui.period = Period(range: .custom, from: a, to: a)
        #expect(DashState(defaults: d).period.onlyDay == "2026-05-01")
    }

    @Test func badOrFutureValuesAreReplaced() throws {
        let d = try memory()
        d.values[SavedView.key] = Data("{".utf8)
        #expect(DashState(defaults: d).sel == "overview" && DashState(defaults: d).period.range == .all)
        var v = SavedView(page: nil, period: Period())
        #expect(v.page == "overview" && v.from == nil)
        v.range = "7 jours"
        #expect(v.period().range == .all)
        v.range = "custom"; v.from = "2026-05-01"
        #expect(v.period().range == .all)   // the end is missing
        v.sort = "plus cher"
        #expect(v.sessionSort == .recent)
        for s in SessionSort.allCases { #expect(SavedView(page: nil, period: Period(), sort: s).sessionSort == s) }
        // What older versions kept has no filter and the usual order.
        let old = try JSONDecoder().decode(SavedView.self, from: Data(#"{"page":"claude","range":"week"}"#.utf8))
        #expect(old.model == nil && old.project == nil && old.sessionSort == .recent)
        v.to = "2026-06-01"
        let now = try #require(Day.date("2026-05-10"))
        let days = v.period(now: now).days()
        #expect(days.from == "2026-05-01" && days.to == "2026-05-10")
    }

    @Test func aPageWithNothingToShowGivesTheOverview() {
        func p(_ id: String, _ status: ProviderStatus) -> ProviderInfo {
            ProviderInfo(id: id, name: id, symbol: "x", status: status, paths: [])
        }
        let list = [p("claude", .active(records: 3)), p("cursor", .detectedNoData(reason: "")), p("kiro", .notInstalled)]
        func page(_ asked: String?, quotas: Set<String> = [], hidden: Set<String> = [], loaded: Bool = true) -> String {
            SavedView.page(asked, providers: list, quotas: quotas, hidden: hidden, loaded: loaded)
        }
        for id in ["overview", "sources", "claude", "cursor"] { #expect(page(id) == id) }
        #expect(page(nil) == "overview" && page("inconnu") == "overview" && page("inconnu", loaded: false) == "overview")
        #expect(page("claude", hidden: ["claude"]) == "overview")
        #expect(page("kiro") == "overview" && page("kiro", quotas: ["kiro"]) == "kiro")
        #expect(page("kiro", loaded: false) == "kiro")   // it may still have past usage
    }
}
