import Foundation
import Testing

@testable import Ember

/// Streak badges and the monthly goal reward.
@Suite struct RewardsTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ day: String) -> Date {
        Forecast.formatter(cal).date(from: day)!.addingTimeInterval(12 * 3600)
    }

    @Test func quietStreakCountsTodayButBadgesNeedFullDays() {
        // Spent on the 2nd and the 6th; quiet the 3rd, 4th, 5th and today (the 7th).
        let daily = ["2026-03-01": 0, "2026-03-02": 4.0, "2026-03-06": 2.0]
        let s = Rewards.quiet(daily: daily, firstDay: "2026-03-01", now: at("2026-03-07"), calendar: cal)
        #expect(s == Streak(current: 1, best: 3))
        let quietToday = Rewards.quiet(daily: daily, firstDay: "2026-03-01", now: at("2026-03-09"), calendar: cal)
        #expect(quietToday == Streak(current: 3, best: 3))  // 7th, 8th, today the 9th: today is not won yet
    }

    @Test func budgetStreakUsesTheDailyShareOfTheMonth() {
        // 31 € in March = 1 € a day.
        let daily = ["2026-03-01": 0.5, "2026-03-02": 1.0, "2026-03-03": 1.2, "2026-03-04": 0.9, "2026-03-05": 0.1]
        let s = Rewards.underBudget(daily: daily, firstDay: "2026-03-01", budget: 31, now: at("2026-03-05"), calendar: cal)
        #expect(s == Streak(current: 2, best: 2))
        #expect(Rewards.underBudget(daily: daily, firstDay: "2026-03-01", budget: 0, now: at("2026-03-05"), calendar: cal) == Streak(current: 0, best: 0))
    }

    @Test func aMonthIsWonWhenItBeatsTheMonthBeforeByTheGoal() {
        let daily = ["2026-01-01": 100.0, "2026-02-10": 85, "2026-03-10": 80, "2026-04-10": 1]
        // −10 %: February (85 ≤ 90) wins, March (80 > 76.5) does not; April is not over.
        #expect(Rewards.keptMonths(daily: daily, firstDay: "2026-01-01", percent: 10, now: at("2026-04-15"), calendar: cal) == ["2026-02"])
        // A history starting mid-January cannot judge February.
        #expect(Rewards.keptMonths(daily: daily, firstDay: "2026-01-12", percent: 10, now: at("2026-04-15"), calendar: cal) == [])
        #expect(Rewards.keptMonths(daily: daily, firstDay: "2026-01-01", percent: 0, now: at("2026-04-15"), calendar: cal) == [])
    }

    @Test func badgesFollowTheBestRunAndShowProgress() {
        let list = Rewards.badges(quiet: Streak(current: 2, best: 7), budget: Streak(current: 9, best: 9), keptMonths: 1)
        #expect(list.filter(\.earned).map(\.id) == ["quiet-3", "quiet-7", "budget-7", "month-1"])
        #expect(list.first { $0.id == "budget-14" }?.progress == 9)
        #expect(Rewards.badges(quiet: Streak(current: 0, best: 0), budget: nil, keptMonths: nil).count == 3)
    }

    @Test func theNextBadgeIsTheSmallestStillToWin() {
        let list = Rewards.badges(quiet: Streak(current: 2, best: 7), budget: nil, keptMonths: 6)
        #expect(Rewards.next(list.filter { $0.family == .quiet })?.id == "quiet-30")
        #expect(Rewards.next(list.filter { $0.family == .month }) == nil)
        #expect(Rewards.next([]) == nil)
    }

    @Test func badgesWonBeforeTheFeatureAreNotAnnounced() {
        let first = Rewards.firstSeen(["quiet-3"], seen: [:], now: 100)
        #expect(first.fresh.isEmpty && first.seen["quiet-3"] == 0)
        let next = Rewards.firstSeen(["quiet-3", "quiet-7"], seen: first.seen, now: 200)
        #expect(next.fresh == ["quiet-7"] && next.seen["quiet-7"] == 200)
        // Nothing won yet: the first badge after that is still announced.
        let empty = Rewards.firstSeen([], seen: [:], now: 100)
        #expect(Rewards.firstSeen(["quiet-3"], seen: empty.seen, now: 300).fresh == ["quiet-3"])
    }
}
