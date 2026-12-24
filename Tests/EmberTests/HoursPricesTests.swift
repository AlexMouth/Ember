import Foundation
import Testing

@testable import Ember

/// Costly hours, price history and discreet mode.
@Suite struct HoursPricesTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Bucket for a UTC day and hour.
    private func bucket(_ day: String, _ hour: Int, _ cost: Double, project: String = "a", provider: String = "claude") -> HourBucket {
        let t = Forecast.formatter(cal).date(from: day)!.timeIntervalSince1970 + Double(hour) * 3600
        return HourBucket(provider: provider, hour: Int(t / 3600), tokens: 10, cost: cost, projectKey: project, model: "m")
    }

    @Test func hoursAreGroupedByWeekdayAndFiltered() {
        // 2026-03-02 is a Monday, 2026-03-08 a Sunday.
        let hours = [bucket("2026-03-02", 9, 1), bucket("2026-03-02", 9, 2), bucket("2026-03-08", 22, 5),
                     bucket("2026-03-08", 23, 1, project: "b"), bucket("2026-02-20", 10, 7), bucket("2026-03-03", 3, 4, provider: "codex")]
        let g = HourGrid(hours, filter: UsageFilter(from: "2026-03-01", to: nil, provider: "claude", project: "a"), calendar: cal)
        #expect(g.cells[0][9] == 3)
        #expect(g.cells[6][22] == 5)
        #expect(g.total == 8)
        #expect(g.dearestDay == 6 && g.dearestHour == 22)
        #expect(abs(g.lateShare - 5.0 / 8) < 1e-9)
        #expect(!g.isWorthShowing)  // two squares only
    }

    @Test func priceChangesGiveTheirEffect() {
        let old = Price(input: 3, output: 15, cacheRead: 0, cacheWrite: 0)
        let new = Price(input: 1, output: 5, cacheRead: 0, cacheWrite: 0)
        let dated = [DatedPrice(from: "", price: old), DatedPrice(from: "2026-03-10", price: new)]
        let rec = { (day: String) in UsageRecord(provider: "claude", model: "m", project: "p", day: day, input: 1_000_000, output: 0) }
        let records = [rec("2026-03-01"), rec("2026-03-12"), rec("2026-03-15")]
        let list = PriceChange.list(records, dated: { $0 == "m" ? dated : nil }) { r, p in Double(r.input) * (p ?? old).input / 1_000_000 }
        #expect(list.count == 1)
        let c = list[0]
        #expect(c.day == "2026-03-10")
        #expect(c.spent == 2 && c.atOldPrice == 6)
        #expect(c.effect == -4)
        #expect(abs(c.outputChange + 2.0 / 3) < 1e-9)
        Discreet.$forced.withValue(false) { #expect(signedMoney(c.effect) == "−4,00\u{00A0}$") }
    }

    @Test func discreetHidesOnScreenButNotInFiles() {
        Discreet.$forced.withValue(true) {
            #expect(money(12.5) == Discreet.mask)
            #expect(signedMoney(-3) == Discreet.mask)
            #expect(Discreet.plain { money(12.5) } == "12,50\u{00A0}$")
        }
        Discreet.$forced.withValue(false) { #expect(money(12.5) == "12,50\u{00A0}$") }
    }
}
