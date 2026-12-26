import Foundation
import Testing

@testable import Ember

@Suite struct ForecastTests {
    /// June 2026 starts on a Monday. Weekdays cost `weekday(date)`, weekends nothing, for the 8 weeks before `now`.
    func forecast(now: (day: Int, hour: Int), spent: Double, history days: Int = 56,
                  weekday: (Date) -> Double = { _ in 10 }) throws -> (MonthForecast, Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: now.day, hour: now.hour)))
        let fmt = Forecast.formatter(cal)
        var daily: [String: Double] = [:]
        for back in 1...days {
            let d = try #require(cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: date)))
            let wd = cal.component(.weekday, from: d)
            daily[fmt.string(from: d)] = wd == 1 || wd == 7 ? 0 : weekday(d)
        }
        return (Forecast.month(spent: spent, daily: daily, now: date, calendar: cal), date, cal)
    }

    @Test func weekendsDoNotInflateTheMonth() throws {
        // Saturday 6, after a full working week: June has 22 weekdays at 10, so 220 in all.
        let (f, now, cal) = try forecast(now: (6, 12), spent: 50)
        #expect(f.byWeekday && f.value == 220)
        #expect(Store.projection(50, now: now, calendar: cal) > 270)  // what the straight line said
        #expect(!f.hasRange)  // every past week was the same
        // Monday 1 at noon: half a day spent, the rest of today still to come.
        #expect(try forecast(now: (1, 12), spent: 5).0.value == 220)
    }

    @Test func pastWeeksGiveTheRange() throws {
        let (f, _, _) = try forecast(now: (6, 12), spent: 50) { d in
            Calendar(identifier: .gregorian).component(.weekOfYear, from: d) % 2 == 0 ? 5 : 15
        }
        #expect(f.hasRange)
        #expect(f.low >= 50 && f.low < f.value && f.value < f.high)
    }

    @Test func tooLittleHistoryKeepsTheStraightLine() throws {
        let (f, now, cal) = try forecast(now: (20, 12), spent: 100, history: 10)
        #expect(!f.byWeekday && !f.hasRange)
        #expect(f.value == Store.projection(100, now: now, calendar: cal))
        // Idle days before the first spend are not history.
        let (g, _, _) = try forecast(now: (20, 12), spent: 0) { _ in 0 }
        #expect(!g.byWeekday)
    }

    @Test func quantilesInterpolate() {
        #expect(Forecast.quantile([], 0.25) == 1)
        #expect(Forecast.quantile([2], 0.75) == 2)
        #expect(Forecast.quantile([1, 2, 3, 4, 5], 0.25) == 2)
        #expect(Forecast.quantile([0.5, 1.5], 0.25) == 0.75)
    }
}
