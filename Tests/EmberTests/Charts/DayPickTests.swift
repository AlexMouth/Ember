import Foundation
import Testing

@testable import Ember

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
