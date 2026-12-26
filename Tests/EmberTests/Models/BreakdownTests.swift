import Foundation
import Testing

@testable import Ember

@Suite struct BreakdownTests {
    @Test func groupsSumsAndSorts() {
        func r(_ m: String, _ p: String, _ n: Int) -> UsageRecord {
            UsageRecord(provider: "x", model: m, project: p, day: "2026-05-01", input: n)
        }
        let rs = [r("a", "p1", 10), r("b", "p1", 30), r("a", "p2", 25), r("c", "p3", 5), r("d", "p3", 5)]
        let byModel = Store.breakdown(rs, by: \.model) { Double($0.input) }
        #expect(byModel.map(\.name) == ["a", "b", "c", "d"])   // ties broken by name
        #expect(byModel[0].cost == 35 && byModel[0].tokens == 35)
        let byProject = Store.breakdown(rs, by: \.project) { Double($0.input) }
        #expect(byProject.map(\.name) == ["p1", "p2", "p3"])
        #expect(Store.breakdown([], by: \.model) { _ in 1 }.isEmpty)
    }

    @Test func emptyGroupsAreLeftOutUnlessAlone() {
        func r(_ m: String, _ n: Int) -> UsageRecord {
            UsageRecord(provider: "x", model: m, project: "", day: "2026-05-01", input: n)
        }
        // A free model with tokens stays, a model without any usage goes.
        #expect(Store.breakdown([r("vide", 0), r("gratuit", 5)], by: \.model) { _ in 0 }.map(\.name) == ["gratuit"])
        #expect(Store.breakdown([r("kiro", 0)], by: \.model) { _ in 0 }.map(\.name) == ["kiro"])
    }

    @Test func barsStackInLegendOrder() {
        func p(_ t: Double, _ s: String) -> SpendChart.Pt { .init(date: Date(timeIntervalSince1970: t), source: s, cost: 1) }
        let want = [p(1, "b"), p(1, "a"), p(1, "Autres"), p(2, "b"), p(2, "a")]
        #expect(SpendChart.ordered(want.reversed(), by: ["b", "a", "Autres"]) == want)
    }

    @Test func calendarFindsTheDayUnderThePointer() {
        func at(_ x: CGFloat, _ y: CGFloat) -> Int? { SpendHeatmap.index(at: CGPoint(x: x, y: y), cols: 10, count: 66) }
        // Squares are 16 points apart, below 18 points for the months.
        #expect(at(0, 18) == 0)
        #expect(at(5, 18 + 16) == 1)
        #expect(at(16, 18) == 7)
        #expect(at(15, 18 + 15) == 0)                  // the gap belongs to the square before it
        #expect(at(9 * 16, 18 + 2 * 16) == 65)         // today
        #expect(at(9 * 16, 18 + 3 * 16) == nil)        // tomorrow
        #expect(at(5, 17) == nil)                      // the months
        #expect(at(-1, 20) == nil)
        #expect(at(10 * 16, 20) == nil)
        #expect(at(5, 18 + 7 * 16) == nil)
    }

    @Test func calendarKeysStayOnDaysThatExist() {
        func move(_ i: Int, _ step: Int) -> Int { SpendHeatmap.move(i, by: step, count: 66) }
        #expect(move(10, 1) == 11 && move(10, -1) == 9)
        #expect(move(10, 7) == 17 && move(10, -7) == 3)
        #expect(move(0, -1) == 0 && move(6, -7) == 6)      // the oldest week
        #expect(move(65, 1) == 65 && move(59, 7) == 59)    // today, and a week that has not come
        #expect(move(58, 7) == 65)
    }

    @Test func calendarSpeaksWhatItShows() throws {
        let date = try #require(Day.date("2026-05-20")), name = SpendHeatmap.dayName(date)
        func spoken(_ rows: [(name: String, cost: Double)], alone: Bool = false) -> String {
            SpendHeatmap.spoken(date, rows: rows, alone: alone)
        }
        #expect(spoken([]) == name + ". Dépense : 0,00\u{00A0}$")
        #expect(spoken([("a", 2), ("b", 3)]) == name + ". Total : 5,00\u{00A0}$. b : 3,00\u{00A0}$. a : 2,00\u{00A0}$")
        #expect(spoken([("a", 2)], alone: true) == name + ". a : 2,00\u{00A0}$. Seul jour affiché")
    }

    @Test func calendarDetailsAddUpToTheTotal() {
        func lines(_ r: [(name: String, cost: Double)]) -> [String] { SpendHeatmap.tipLines(r).map { "\($0.0)=\($0.1)" } }
        #expect(lines([]) == ["Dépense=0.0"])
        #expect(lines([("a", 2)]) == ["a=2.0"])
        #expect(lines([("a", 2), ("b", 3)]) == ["Total=5.0", "b=3.0", "a=2.0"])
        // "Autres" never stands for a single line.
        #expect(lines([("a", 1), ("b", 2), ("c", 3), ("d", 4), ("e", 5)]) == ["Total=15.0", "e=5.0", "d=4.0", "c=3.0", "b=2.0", "a=1.0"])
        #expect(lines([("a", 1), ("b", 2), ("c", 3), ("d", 4), ("e", 5), ("f", 6)])
                == ["Total=21.0", "f=6.0", "e=5.0", "d=4.0", "c=3.0", "Autres=3.0"])
    }

    @Test func projectionCountsTheHoursElapsedToday() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "UTC"))
        func project(_ day: Int, _ hour: Int) throws -> Double {
            let now = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour)))
            return Store.projection(30, now: now, calendar: cal)
        }
        #expect(try project(1, 2) == 900)          // the first day counts as a full one
        #expect(try project(2, 12) == 600)         // 1.5 days out of 30
        #expect(try project(16, 0) == 60)
        #expect(try project(30, 23) > 30)
    }

    @Test func decimalsAreFrench() {
        #expect(decimal(1.84) == "1,8")
        #expect(decimal(-37) == "−37,0")
        #expect(decimal(3.2, signed: true) == "+3,2")
        #expect(decimal(-0.01) == "0,0")
        #expect(compact(1_250_000_000) == "1,3G")
        #expect(shareText(0.018) == "1,8 %")
    }
}
