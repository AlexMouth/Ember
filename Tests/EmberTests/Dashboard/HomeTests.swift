import Foundation
import Testing
@testable import Ember

struct HomeTests {
    @Test func summarySaysTheChangeAndTheBudget() {
        let less = HomeSummary.sentence(month: 88, lastMonth: 100, projection: 90, budget: 100)
        #expect(less.contains("12" + Lang.percent))
        #expect(less.contains(money(100)))
        let over = HomeSummary.sentence(month: 120, lastMonth: 100, projection: 150, budget: 100)
        #expect(over.contains("20" + Lang.percent))
        #expect(over.contains(money(50)))
        // Nothing to compare, no budget: only the month and where it ends.
        let plain = HomeSummary.sentence(month: 10, lastMonth: nil, projection: 30, budget: 0)
        #expect(!plain.contains(Lang.percent))
        #expect(plain.contains(money(30)))
    }

    @Test func lastMonthStopsAtTheSameDay() throws {
        let cal = Calendar.current
        let now = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 31, hour: 12)))
        let rec = { (day: String, cost: Double) in UsageRecord(provider: "claude", model: "m", project: "p", day: day, input: Int(cost), output: 0) }
        let rs = [rec("2026-02-10", 5), rec("2026-02-28", 7), rec("2026-03-01", 100), rec("2026-01-31", 1)]
        // March 31 is compared with all of February, which ends on the 28th.
        #expect(HomeSummary.lastMonthSoFar(rs, now: now, cost: { Double($0.input) }) == 12)
        let mid = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 15, hour: 12)))
        #expect(HomeSummary.lastMonthSoFar(rs, now: mid, cost: { Double($0.input) }) == 5)
        // No usage known that far back: no comparison.
        #expect(HomeSummary.lastMonthSoFar([rec("2026-03-01", 100)], now: mid, cost: { Double($0.input) }) == nil)
    }

    @Test func lookoutPutsWarningsThenTheBiggestSavings() {
        let items = [
            LookoutItem(id: "cache", symbol: "", title: "", detail: ""),
            LookoutItem(id: "small", symbol: "", title: "", detail: "", saving: 3),
            LookoutItem(id: "big", symbol: "", title: "", detail: "", saving: 40),
            LookoutItem(id: "quota", symbol: "", title: "", detail: "", urgent: true),
        ]
        #expect(LookoutItem.sorted(items).map(\.id) == ["quota", "big", "small", "cache"])
    }

    @Test func layoutKeepsOrderAndHiddenCards() {
        #expect(HomeLayout("") == HomeLayout.standard)
        var l = HomeLayout.standard
        l.move(.small, by: -1)
        l.hidden.insert(.lookout)
        let back = HomeLayout(l.text)
        #expect(back == l)
        #expect(back.visible.first == .limits)
        #expect(back.order.firstIndex(of: .small)! < back.order.firstIndex(of: .lookout)!)
        // The first visible card can't go higher; hidden cards are skipped when moving.
        #expect(!back.canMove(.limits, by: -1))
        #expect(!back.canMove(.analyses, by: 1))
    }

    @Test func layoutForgivesUnknownAndMissingCards() {
        let l = HomeLayout("money,nope,-limits,money")
        #expect(l.order.firstIndex(of: .money)! < l.order.firstIndex(of: .limits)!)
        #expect(l.order.firstIndex(of: .lookout) == HomeLayout.standard.order.firstIndex(of: .lookout))  // missing: back at its usual place
        #expect(l.hidden == [.limits])
        #expect(Set(l.order) == Set(HomeCard.allCases))
        #expect(l.order.count == HomeCard.allCases.count)
    }

    @Test func analysesPageIsKept() {
        #expect(SavedView.page("analyses", providers: [], quotas: [], hidden: [], loaded: true) == "analyses")
    }

    @Test func aiColorsAvoidStatusColors() {
        for (id, c) in providerColors where id != "claude" {
            #expect(c != .green && c != .red && c != .orange && c != .mint)
        }
    }
}
