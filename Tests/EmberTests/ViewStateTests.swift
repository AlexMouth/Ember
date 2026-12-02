import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

// MARK: - CSV

@Suite struct CSVTests {
    @Test func plainFieldsUntouched() {
        #expect(Store.csvField("claude-sonnet-4-5") == "claude-sonnet-4-5")
        #expect(Store.csvField("") == "")
        #expect(Store.csvField("-12.5") == "-12.5")   // negative numbers stay numbers
    }

    @Test func quotingRules() {
        #expect(Store.csvField("a,b") == "\"a,b\"")
        #expect(Store.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(Store.csvField("two\nlines") == "\"two\nlines\"")
        #expect(Store.csvField("cr\rhere") == "\"cr\rhere\"")
    }

    @Test func formulaInjectionNeutralised() {
        #expect(Store.csvField("=SUM(A1)") == "'=SUM(A1)")
        #expect(Store.csvField("+cmd") == "'+cmd")
        #expect(Store.csvField("@x") == "'@x")
        #expect(Store.csvField("=a,b") == "\"'=a,b\"")
    }

    @Test func rowUsesCRLF() {
        #expect(Store.csvRow(["a", "b,c", "1"]) == "a,\"b,c\",1\r\n")
    }

    @Test func sessionsKeepTheirOrderAndLocalTime() throws {
        let start = Date(timeIntervalSince1970: 1_795_000_000)  // 2026-11-18 11:06:40 UTC
        func s(_ id: String, _ project: String, cost: Double) -> SessionInfo {
            SessionInfo(id: id, projectKey: "/secret/" + project, project: project, model: "claude-opus-5-5", start: start,
                        last: start.addingTimeInterval(5_400), messages: 12, tokens: 3_456, cost: cost, active: 1_530)
        }
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        let lines = Store.sessionsCSV([s("b", "site, web", cost: 2), s("a", "=calc", cost: 0.123456)], timeZone: paris)
            .components(separatedBy: "\r\n")
        #expect(lines == [
            "session,start,last_message,project,model,messages,tokens,active_minutes,cost_usd",
            "b,2026-11-18 12:06:40,2026-11-18 13:36:40,\"site, web\",claude-opus-5-5,12,3456,25.5,2.0000",
            "a,2026-11-18 12:06:40,2026-11-18 13:36:40,'=calc,claude-opus-5-5,12,3456,25.5,0.1235",
            "",
        ])
        // The folder of a project is never written.
        #expect(!lines.joined().contains("secret"))
        #expect(Store.sessionsCSV([]) == "session,start,last_message,project,model,messages,tokens,active_minutes,cost_usd\r\n")
    }
}

// MARK: - Filters

@MainActor @Suite struct FilterTests {
    func r(_ day: String, _ model: String, _ key: String, provider: String = "claude") -> UsageRecord {
        var r = UsageRecord(provider: provider, model: model, project: "site", day: day, input: 1)
        r.projectKey = key
        return r
    }

    @Test func everyConditionApplies() {
        let a = r("2026-05-01", "m1", "/a/site"), b = r("2026-05-03", "m2", "/b/site", provider: "codex")
        #expect(UsageFilter().contains(a) && UsageFilter().contains(b))
        #expect(UsageFilter(project: "/a/site").contains(a) && !UsageFilter(project: "/a/site").contains(b))
        #expect(UsageFilter(model: "m2").contains(b) && !UsageFilter(model: "m2").contains(a))
        #expect(!UsageFilter(provider: "codex", model: "m1").contains(a))
        let days = UsageFilter(from: "2026-05-01", to: "2026-05-03")
        #expect(days.contains(a) && days.contains(b))   // both ends included
        #expect(!UsageFilter(from: "2026-05-02").contains(a) && !UsageFilter(to: "2026-05-02").contains(b))
    }

    @Test func periodsGiveDays() throws {
        let now = try #require(Day.date("2026-05-10")), start = try #require(Day.date("2026-04-02"))
        #expect(Period(range: .week).days(now: now) == ("2026-05-04", nil))
        #expect(Period(range: .all).days(now: now) == (nil, nil))
        #expect(Period(range: .custom, from: now, to: start).days() == ("2026-04-02", "2026-05-10"))
    }

    @Test func storeFollowsNewRecords() throws {
        let store = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        store.records = [r("2026-05-01", "m1", "/a/site"), r("2026-05-01", "m1", "/b/site")]
        let f = UsageFilter(project: "/b/site")
        #expect(store.filtered(f).count == 1)
        store.records.append(r("2026-05-02", "m1", "/b/site"))
        #expect(store.filtered(f).count == 2)
    }
}

@MainActor @Suite struct DayPickTests {
    @Test func aDayIsShownAloneThenThePeriodComesBack() throws {
        let a = try #require(Day.date("2026-05-01")), b = try #require(Day.date("2026-05-02"))
        let ui = DashState()
        ui.period.range = .week
        let week = ui.period
        ui.pick(a)
        #expect(ui.period.onlyDay == "2026-05-01" && ui.periodBefore == week)
        ui.pick(b)   // another day keeps the same way back
        #expect(ui.period.onlyDay == "2026-05-02" && ui.periodBefore == week)
        ui.pick(b)
        #expect(ui.period == week && ui.periodBefore == nil)
    }

    @Test func aPeriodChangedByHandIsNotUndone() throws {
        let a = try #require(Day.date("2026-05-01"))
        let ui = DashState()
        ui.period.range = .week
        ui.pick(a)
        ui.period.range = .month
        #expect(ui.periodBefore == nil)
        ui.period.range = .custom   // the same dates again, but picked by hand
        #expect(ui.period.onlyDay == "2026-05-01" && ui.periodBefore == nil)
        ui.pick(a)
        #expect(ui.period.range == .all)
    }
}

@MainActor @Suite struct CompareTests {
    let cal = Calendar.current

    func at(_ day: String, _ hour: Int, _ minute: Int = 0) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(cal.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    func r(_ day: String, _ tokens: Int, provider: String = "claude", model: String = "m", key: String = "/a") -> UsageRecord {
        UsageRecord(provider: provider, model: model, project: "p", day: day, input: tokens, projectKey: key)
    }

    func store(_ records: [UsageRecord], _ hours: [HourBucket] = []) throws -> Store {
        let s = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        s.records = records; s.hours = hours
        return s
    }

    func custom(_ from: String, _ to: String) throws -> Period {
        Period(range: .custom, from: try #require(Day.date(from)), to: try #require(Day.date(to)))
    }

    @Test func eachPeriodHasTheSameLengthBefore() throws {
        let now = try at("2026-05-20", 14, 30)
        func days(_ p: Period) -> [String]? {
            p.previous(now: now).map { [Day.string($0.first), Day.string($0.last), $0.cutoff.map { $0.formatted(.iso8601) } ?? ""] }
        }
        func time(_ day: String) throws -> String { try at(day, 14, 30).formatted(.iso8601) }
        #expect(days(Period(range: .all)) == nil)
        #expect(days(Period(range: .today)) == ["2026-05-19", "2026-05-19", try time("2026-05-19")])
        #expect(days(Period(range: .week)) == ["2026-05-07", "2026-05-13", try time("2026-05-13")])
        #expect(days(Period(range: .month)) == ["2026-03-22", "2026-04-20", try time("2026-04-20")])
        #expect(days(try custom("2026-05-10", "2026-05-12")) == ["2026-05-07", "2026-05-09", ""])
        #expect(days(try custom("2026-05-12", "2026-05-10")) == ["2026-05-07", "2026-05-09", ""])
        #expect(days(try custom("2026-05-20", "2026-05-20")) == days(Period(range: .today)))
        #expect(days(try custom("2026-05-19", "2026-05-25")) == ["2026-05-17", "2026-05-18", try time("2026-05-18")])
        #expect(days(try custom("2026-05-21", "2026-05-22")) == nil)   // not there yet
    }

    /// Across both changes of time of a year, wherever the tests run in Europe or in America.
    @Test func clockChangesDoNotShiftDays() throws {
        let now = try at("2026-12-01", 12)
        for (from, to, first, last) in [("2026-03-07", "2026-04-05", "2026-02-05", "2026-03-06"),
                                        ("2026-10-20", "2026-11-03", "2026-10-05", "2026-10-19")] {
            let p = try #require(try custom(from, to).previous(now: now))
            #expect(Day.string(p.first) == first && Day.string(p.last) == last)
        }
    }

    @Test func aRunningDayStopsTheBaseAtTheSameTime() throws {
        let now = try at("2026-05-20", 14, 30)
        func h(_ hour: Int, _ tokens: Int, model: String = "m", key: String = "/a") throws -> HourBucket {
            HourBucket(provider: "claude", hour: Int(try at("2026-05-19", hour).timeIntervalSince1970 / 3600),
                       tokens: tokens, cost: 0, projectKey: key, model: model)
        }
        let s = try store([r("2026-05-01", 1), r("2026-05-19", 1300), r("2026-05-20", 300), r("2026-05-20", 50, model: "n")],
                          [try h(9, 100), try h(14, 200), try h(20, 1000), try h(9, 25, model: "n"), try h(9, 0, key: "/b")])
        // Only meaningful where hours start on the hour; the share of 14 h still counts for half.
        if cal.timeZone.secondsFromGMT(for: now) % 3600 == 0 {
            #expect(s.changes(Period(range: .today), model: "m", now: now)?.tokens.long == "+50 % par rapport à hier à la même heure")
            #expect(s.changes(Period(range: .today), model: "n", now: now)?.tokens.long.hasPrefix("+100 %") == true)
            #expect(s.changes(Period(range: .today), project: "/a", now: now)?.tokens.long.hasPrefix("+56 %") == true)
        }
        #expect(s.changes(Period(range: .all), now: now) == nil)
    }

    @Test func wholeAndRunningDaysAddUp() throws {
        let now = try at("2026-05-20", 12)
        let hour = Int(try at("2026-05-13", 8).timeIntervalSince1970 / 3600)
        let s = try store([r("2026-05-01", 1), r("2026-05-08", 60), r("2026-05-13", 900), r("2026-05-18", 50)],
                          [HourBucket(provider: "claude", hour: hour, tokens: 40, cost: 0, projectKey: "/a", model: "m")])
        #expect(s.changes(Period(range: .week), now: now)?.tokens.long == "−50 % par rapport aux 7 jours précédents")
    }

    @Test func filtersApplyToBothSides() throws {
        let now = try at("2026-05-20", 12)
        let s = try store([r("2026-05-01", 1), r("2026-05-01", 1, provider: "codex"),
                           r("2026-05-09", 100), r("2026-05-09", 900, provider: "codex"), r("2026-05-09", 10, key: "/b"),
                           r("2026-05-10", 120), r("2026-05-10", 30, key: "/b")])
        let day = try custom("2026-05-10", "2026-05-10")
        #expect(s.changes(day, provider: "claude", project: "/a", now: now)?.tokens.long == "+20 % par rapport à la veille")
        #expect(s.changes(day, project: "/b", now: now)?.tokens.long.hasPrefix("+200 %") == true)
        #expect(s.changes(day, provider: "codex", now: now)?.tokens.long.hasPrefix("−100 %") == true)
    }

    @Test func aShortHistoryIsNotCompared() throws {
        let now = try at("2026-05-20", 12), day = try custom("2026-05-10", "2026-05-11")
        func long(_ rs: [UsageRecord]) throws -> String? { try store(rs).changes(day, now: now)?.tokens.long }
        let short = "historique trop court pour comparer"
        #expect(try long([r("2026-05-09", 10), r("2026-05-10", 10)]) == short)
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10)])?.hasPrefix("0 %") == true)
        // One agent known long enough does not make up for another.
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-10", 5, provider: "codex")]) == short)
        let mixed = try store([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-10", 5, provider: "codex")])
        let help = try #require(mixed.changes(day, now: now)?.cost.help)
        #expect(help.contains(": codex.") && !help.contains("claude"))
        #expect(mixed.changes(day, provider: "claude", now: now)?.tokens.long.hasPrefix("0 %") == true)
        // An agent not used in either period does not matter.
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-19", 5, provider: "codex")])?.hasPrefix("0 %") == true)
        #expect(try long([r("2026-05-01", 10), r("2026-05-10", 10)]) == "rien les 2 jours précédents")
        #expect(try long([r("2026-05-01", 10)]) == "")
    }

    @Test func amountsStayReadable() {
        #expect(ChangeText.amount(112, 100) == "+12 %" && ChangeText.amount(88, 100) == "−12 %")
        #expect(ChangeText.amount(99.8, 100) == "0 %" && ChangeText.amount(0, 100) == "−100 %")
        #expect(ChangeText.amount(1400, 100) == "×14")
    }

    @Test func hoursKeepTheirModel() {
        func e(_ key: String, _ model: String) -> Entry { Entry(key: key, ts: 3600, model: model, project: "p", input: 5, output: 0, cacheRead: 0, cacheWrite: 0) }
        let (_, hours) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: [e("1", "a"), e("2", "b"), e("3", "b")]))])
        #expect(Dictionary(hours.map { ($0.model, $0.tokens) }, uniquingKeysWith: +) == ["a": 5, "b": 10])
    }
}

@MainActor @Suite struct ExportTests {
    @Test func exportFollowsItsChoicesAndHidesFolders() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("q.json")), start: false)
        func r(_ provider: String, _ day: String, _ model: String, _ project: String) -> UsageRecord {
            UsageRecord(provider: provider, model: model, project: project, day: day, input: 1, projectKey: "/secret/path/" + project)
        }
        store.records = [r("codex", "2026-05-03", "m2", "site"), r("claude", "2026-05-02", "m1", "site"),
                         r("claude", "2026-05-01", "m1", "api")]
        func rows(_ s: String) -> [Substring] { s.split(whereSeparator: \.isNewline) }
        let all = store.csv(store.filtered(ExportOptions().filter))
        #expect(rows(all).count == 4 && !all.contains("/secret"))
        #expect(rows(all)[1].hasPrefix("2026-05-01"))   // oldest first
        let one = ExportOptions(provider: "claude", project: "/secret/path/site")
        #expect(rows(store.csv(store.filtered(one.filter))).count == 2)
        one.period = Period(range: .custom, from: try #require(Day.date("2026-05-03")), to: try #require(Day.date("2026-05-04")))
        #expect(store.filtered(one.filter).isEmpty)
        one.provider = nil
        #expect(store.filtered(one.filter).map(\.provider) == ["codex"])
    }
}

@Suite struct SessionListTests {
    @Test func sessionsTouchingThePeriodAreKept() throws {
        func s(_ id: String, _ start: String, _ last: String, _ key: String) throws -> SessionInfo {
            SessionInfo(id: id, projectKey: key, project: "p", model: "m", start: try #require(Day.date(start)),
                        last: try #require(Day.date(last)).addingTimeInterval(86_399), messages: 1, tokens: 1, cost: 1, active: 0)
        }
        let list = [try s("new", "2026-05-06", "2026-05-06", "/a"), try s("over", "2026-05-01", "2026-05-03", "/a"),
                    try s("old", "2026-05-01", "2026-05-01", "/b")]
        func ids(_ f: UsageFilter) -> [String] { SessionInfo.matching(list, f).map(\.id) }
        #expect(ids(UsageFilter()) == ["new", "over", "old"])
        #expect(ids(UsageFilter(from: "2026-05-03")) == ["new", "over"])
        #expect(ids(UsageFilter(from: "2026-05-02", to: "2026-05-05")) == ["over"])
        #expect(ids(UsageFilter(to: "2026-05-01")) == ["over", "old"])
        #expect(ids(UsageFilter(model: "other", project: "/b")) == ["old"])
    }

    func s(_ id: String, _ project: String, _ model: String = "claude-opus-4-5", last: Double = 0, tokens: Int = 0,
           cost: Double = 0, active: Double = 0) -> SessionInfo {
        SessionInfo(id: id, projectKey: project, project: project, model: model, start: Date(timeIntervalSince1970: 0),
                    last: Date(timeIntervalSince1970: last), messages: 1, tokens: tokens, cost: cost, active: active)
    }

    @Test func sessionsAreSortedThenTheMostRecentFirst() {
        let list = [s("a", "p", last: 1, tokens: 5, cost: 2, active: 60), s("b", "p", last: 2, tokens: 9, cost: 2, active: 30),
                    s("c", "p", last: 3, tokens: 1, cost: 7, active: 60), s("d", "p", last: 3, tokens: 1, cost: 1, active: 10)]
        func ids(_ sort: SessionSort) -> String { sort.sorted(list).map(\.id).joined() }
        #expect(ids(.recent) == "dcba")
        #expect(ids(.cost) == "cbad")
        #expect(ids(.active) == "cabd")
        #expect(ids(.tokens) == "badc")
    }

    @Test func everyWordIsSearchedInTheProjectOrTheModel() {
        let list = [s("a", "Café"), s("b", "cafe-api", "claude-sonnet-4-5"), s("c", "")]
        func ids(_ query: String) -> String { SessionInfo.search(list, query).map(\.id).joined() }
        #expect(ids("") == "abc" && ids("  ") == "abc")
        #expect(ids("CAFE") == "ab")
        #expect(ids(" sonnet  café ") == "b")   // one word in the model, the other in the project
        #expect(ids("sans projet") == "c")
        #expect(ids("café rien").isEmpty)
    }

    @Test func anotherOrderOrSearchShowsTheFirstRowsAgain() {
        let list = SessionListState()
        list.count = 45
        list.sort = .cost
        #expect(list.count == ListLength.start)
        list.count = 45
        list.query = " "
        #expect(list.count == ListLength.start && !list.isSearching)
        list.count = 45
        list.query = " "   // same text: a field can write it again
        #expect(list.count == 45)
    }
}

// MARK: - Last 7 days

@MainActor @Suite struct WeekTests {
    func store(_ records: [UsageRecord]) throws -> Store {
        let s = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        s.records = records
        return s
    }

    func r(_ day: String, _ tokens: Int, provider: String = "claude") -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-sonnet-4-5", project: "p", day: day, input: tokens, projectKey: "/a")
    }

    @Test func eachOfTheSevenDaysHasItsSpend() throws {
        // A change of time falls within these days, in Europe and in America.
        for (today, before, first) in [("2026-03-30", "2026-03-23", "2026-03-24"), ("2026-11-02", "2026-10-26", "2026-10-27"),
                                       ("2026-03-10", "2026-03-03", "2026-03-04")] {
            let start = try #require(Day.date(today))
            let now = try #require(Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: start))
            let records = [r(before, 9_000_000), r(first, 1_000_000), r(today, 1_000_000), r(today, 2_000_000, provider: "codex"),
                           r("2027-01-01", 5_000_000)]
            let s = try store(records)
            let week = s.week(now: now)
            try #require(week.count == 7)
            #expect(Set(week.map { Day.string($0.date) }).count == 7)
            #expect(Day.string(week[0].date) == first && Day.string(week[6].date) == today)
            #expect(week[0].cost == s.cost(records[1]) && s.cost(records[1]) > 0)
            #expect(abs(week[6].cost - s.cost(records[2]) - s.cost(records[3])) < 0.0001)
            #expect(week.dropFirst().dropLast().allSatisfy { $0.cost == 0 })
        }
    }

    @Test func noUsageGivesSevenEmptyDays() throws {
        #expect(try store([]).week().map(\.cost) == Array(repeating: 0, count: 7))
    }

    @Test func barsFollowTheSpend() {
        #expect(WeekChart.barHeight(10, top: 10) == WeekChart.height)
        #expect(WeekChart.barHeight(5, top: 10) == WeekChart.height / 2)
        #expect(WeekChart.barHeight(0.001, top: 10) == 2)
        #expect(WeekChart.barHeight(0, top: 0) == 0)
    }
}

// MARK: - Page, period, filters and order kept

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
