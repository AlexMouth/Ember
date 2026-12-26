import Foundation
import Testing

@testable import Ember

@Suite struct QuotaTests {
    private func info(used: Double, hoursElapsed: Double, window: String = "5 h") -> QuotaInfo {
        let mins = Double(QuotaMath.minutes(window))
        let reset = Date().addingTimeInterval(mins * 60 - hoursElapsed * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: window, usedPercent: used, resetsAt: reset, source: "live"), samples: [])
    }

    @Test func labelMinutes() {
        #expect(QuotaMath.minutes("5 h") == 300)
        #expect(QuotaMath.minutes("7 j") == 10_080)
        #expect(QuotaMath.label(minutes: 300) == "5 h")
    }

    @Test func evenBurnIsOnPace() {
        let i = info(used: 50, hoursElapsed: 2.5)
        #expect(abs(i.ahead) < 1)
        #expect(!i.willRunOut)
    }

    @Test func fastBurnRunsOut() {
        let i = info(used: 80, hoursElapsed: 2)
        #expect(i.willRunOut)
        #expect((i.projected ?? 0) < 0)
    }

    // MARK: 5 h session estimate

    /// Three past sessions at $0.20 per point, the last one resetting at t = 600 000.
    private var pastSamples: [QuotaSample] {
        [200_400.0, 400_200, 600_000].map {
            QuotaSample(provider: "claude", label: "5 h", t: $0 - 60, used: 10, resets: $0, src: "live")
        }
    }
    private let pastCosts: [(ts: Double, cost: Double)] = [200_400.0, 400_200, 600_000].map { ($0 - 3_600, 2) }

    @Test func noMessageSinceResetMeansNoOpenSession() {
        let e = SessionEstimate.make(samples: pastSamples, costs: pastCosts, now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func openSessionIsEstimatedFromSpend() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 609_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 610_000))
        #expect(abs((e.used ?? -1) - 20) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 604_800 + 18_000))  // first message rounded down to 10 min
    }

    @Test func messageAfterTheSessionEndsOpensANewOne() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 623_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 624_000))
        #expect(abs((e.used ?? -1) - 5) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 622_800 + 18_000))
        // Past its own end, that session is closed too.
        #expect(SessionEstimate.make(samples: pastSamples, costs: costs, now: 650_000)?.resetsAt == nil)
    }

    @Test func weeklyOnlyReadingMeansNoSessionWasOpen() {
        let weekly = QuotaSample(provider: "claude", label: "7 j", t: 606_000, used: 22, resets: 900_000, src: "live")
        let e = SessionEstimate.make(samples: pastSamples + [weekly], costs: pastCosts + [(ts: 605_000, cost: 3)], now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func estimateNeedsEnoughHistory() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3)]
        let e = try #require(SessionEstimate.make(samples: Array(pastSamples.suffix(1)), costs: costs, now: 610_000))
        #expect(e.used == nil && e.resetsAt != nil)
        #expect(SessionEstimate.make(samples: [], costs: costs, now: 610_000) == nil)
    }

    // MARK: stale readings

    private func weekly(readings: [(age: Double, src: String)], source: String = "live") -> QuotaInfo {
        let now = Date().timeIntervalSince1970, reset = now + 3 * 86_400
        let s = readings.map { QuotaSample(provider: "claude", label: "7 j", t: now - $0.age, used: 22, resets: reset, src: $0.src) }
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: "7 j", usedPercent: 22,
                                        resetsAt: Date(timeIntervalSince1970: reset), source: source), samples: s)
    }

    @Test func recentReadingIsNotStale() {
        let i = weekly(readings: [(600, "live")])
        #expect(!i.isStale && i.projected != nil)
        #expect(i.series.last?.0 == i.now)
    }

    @Test func aPointIsAddedOnlyWhereTheSeriesCrossesThePace() {
        let now = Date().timeIntervalSince1970
        func info(_ readings: [(hoursAgo: Double, used: Double)]) -> QuotaInfo {
            QuotaInfo(q: QuotaWindow(provider: "test", label: "5 h", usedPercent: readings.last!.used,
                                     resetsAt: Date(timeIntervalSince1970: now + 3600), source: "live"),
                      samples: readings.map { QuotaSample(provider: "test", label: "5 h", t: now - $0.hoursAgo * 3600, used: $0.used,
                                                          resets: now + 3600, src: "live") })
        }
        // Four hours in: more used than the even pace at one hour (20 %), less at four (80 %).
        let crossing = info([(3, 40), (0.01, 60)])
        let added = crossing.seriesAndCrossings.filter { p in !crossing.series.contains { $0.0 == p.0 } }
        #expect(added.count == 1)
        if let p = added.first {
            #expect(abs(p.1 - crossing.pace(at: p.0)) < 0.001)
            #expect(p.0.timeIntervalSince1970 > now - 3 * 3600 && p.0.timeIntervalSince1970 < now)
        }
        let ahead = info([(3, 40), (0.01, 90)])
        #expect(ahead.seriesAndCrossings.count == ahead.series.count)
    }

    @Test func oldReadingHasNoProjectionNorFlatTail() {
        let i = weekly(readings: [(90_000, "live"), (86_400, "live")])
        #expect(i.isStale && i.projected == nil && !i.willRunOut)
        #expect(i.series.last?.0 == i.readAt)
        #expect(i.remaining == 78)
    }

    @Test func reconstructedPointsAreNotReadings() {
        #expect(weekly(readings: [(86_400, "live"), (60, "reconstitué")]).isStale)
        #expect(weekly(readings: [(60, "reconstitué")]).readAt == nil)
    }

    @Test func localLogsNeverGoStale() {
        let i = weekly(readings: [(86_400, "journal local")], source: "journal local")
        #expect(!i.isStale && i.projected != nil)
    }

    @Test func slowBurnIsAhead() {
        #expect(info(used: 10, hoursElapsed: 3).ahead > 0)
    }
}
