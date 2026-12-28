import Foundation
import Testing

@testable import Ember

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

    @Test func spendAddsUpDayAfterDay() throws {
        let span = Comparison.Span(from: try #require(Day.date("2026-05-01")), to: try #require(Day.date("2026-05-31")))
        let rs = [r("2026-05-01", 2), r("2026-05-03", 1), r("2026-05-03", 4), r("2026-05-20", 100)]
        // Stops today, in the middle of the period.
        #expect(Comparison.running(rs, over: span, now: try at("2026-05-04", 9)) { Double($0.input) } == [2, 2, 7, 7])
        #expect(Comparison.running(rs, over: span, now: try at("2026-06-10", 9)) { Double($0.input) }.count == 31)
    }

    @Test func theGapInOneSentence() {
        func say(_ a: [Double], _ b: [Double], _ partial: Bool = false) -> String { Comparison.verdict(a: a, b: b, name: "Avril", partial: partial) }
        #expect(say([50, 100], [60, 150]) == "50 % de plus que « Avril »")
        #expect(say([50, 100], [60, 80]) == "20 % de moins que « Avril »")
        #expect(say([100], [101]) == "Presque autant que « Avril »")
        #expect(say([10], [40]) == "4 fois plus que « Avril »")
        // The running period is only compared with the same number of days.
        #expect(say([10, 20, 90], [15, 30], true) == "50 % de plus que « Avril », au même stade")
        #expect(say([], [1]) == "Rien à comparer")
        #expect(say([0], [1]) == "Aucune dépense sur « Avril »")
    }

    @Test func barsSuitThePeriod() {
        #expect(SpendGrouping.suited(days: 7) == .day && SpendGrouping.suited(days: 30) == .day)
        #expect(SpendGrouping.suited(days: 90) == .week && SpendGrouping.suited(days: 400) == .month)
    }

    @Test func aFewDatesUnderTheBars() {
        let days = (0..<30).map { Date(timeIntervalSince1970: Double($0) * 86_400) }
        #expect(SpendChart.labelled(days + days) == [0, 6, 12, 18, 24].map { days[$0] })
        #expect(SpendChart.labelled(Array(days.prefix(3))) == Array(days.prefix(3)))
        #expect(SpendChart.labelled([]).isEmpty)
    }
}
