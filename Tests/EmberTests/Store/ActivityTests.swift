import Combine
import Foundation
import Testing

@testable import Ember

@MainActor @Suite struct ActivityTests {
    /// A refresh that brings nothing new must not draw the window again.
    @Test func refreshStateDoesNotRedrawOnceThereIsSomethingToShow() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("q.json")), start: false)
        store.records = [UsageRecord(Entry(key: "a", ts: 1_780_000_000, model: "claude-sonnet-4-5", project: "site", input: 1, output: 1,
                                           cacheRead: 0, cacheWrite: 0), provider: "claude")]
        var draws = 0, spinner = 0
        let bag = [store.objectWillChange.sink { draws += 1 }, store.activity.objectWillChange.sink { spinner += 1 }]
        defer { bag.forEach { $0.cancel() } }

        store.lastRefresh = Date()
        #expect(draws == 1)  // from "Reading…" to the numbers
        store.refreshing = true
        store.refreshing = false
        store.lastRefresh = Date()
        store.redrawIfOld()
        #expect(draws == 1 && spinner == 4)

        store.redrawnAt = Date().addingTimeInterval(-120)
        store.redrawIfOld()  // time moved the forecasts
        #expect(draws == 2)

        store.records = []
        draws = 0
        store.refreshing = true  // nothing read yet: the pages say so
        #expect(draws == 1)
    }

    @Test func outlineKeepsTheShapeOfTheCurve() {
        let now = Date(timeIntervalSince1970: 1_780_000_000), t0 = now.timeIntervalSince1970 - 6000
        let levels: [Double] = [10, 10, 10, 10, 20, 20, 30, 30, 30, 30]
        let samples = levels.enumerated().map {
            QuotaSample(provider: "claude", label: "5 h", t: t0 + Double($0) * 600, used: $1, resets: now.timeIntervalSince1970 + 3600, src: "live")
        }
        let i = QuotaInfo(q: QuotaWindow(provider: "claude", label: "5 h", usedPercent: 30, resetsAt: now.addingTimeInterval(3600), source: "live"),
                          samples: samples, now: now)
        let all = i.series, few = i.outline
        #expect(few.count < all.count && few.first! == all.first! && few.last! == all.last!)
        // Every point left out sits on the straight line between its neighbours.
        for p in all {
            let a = few.last { $0.0 <= p.0 }!, b = few.first { $0.0 >= p.0 }!
            let span = b.0.timeIntervalSince(a.0)
            #expect(abs((span == 0 ? a.1 : a.1 + (b.1 - a.1) * p.0.timeIntervalSince(a.0) / span) - p.1) < 0.0001)
        }
    }
}
