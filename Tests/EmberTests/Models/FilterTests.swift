import Foundation
import Testing

@testable import Ember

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
