import Foundation
import Testing

@testable import Ember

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
