import Foundation
import Testing

@testable import Ember

@Suite struct QuotaVerdictTests {
    private func info(used: Double, hoursElapsed: Double, window: String = "7 j", read: Double? = nil) -> QuotaInfo {
        let reset = Date().addingTimeInterval(Double(QuotaMath.minutes(window)) * 60 - hoursElapsed * 3600)
        let samples = read.map { [QuotaSample(provider: "claude", label: window, t: Date().timeIntervalSince1970 - $0 * 3600, used: used,
                                              resets: reset.timeIntervalSince1970, src: "live")] } ?? []
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: window, usedPercent: used, resetsAt: reset, source: "live"), samples: samples)
    }

    @Test func saysWhenAQuotaRunsOut() {
        let v = QuotaVerdict.make(info(used: 80, hoursElapsed: 72), name: "Claude")
        #expect(v.mood == .fast)
        #expect(v.title.hasPrefix("Ta semaine Claude s'arrête"))
        #expect(v.detail.hasSuffix("avant le reset"))
        #expect(QuotaVerdict.make(info(used: 90, hoursElapsed: 2, window: "5 h"), name: "Claude").title.hasPrefix("Ta session Claude s'arrête vers"))
    }

    @Test func otherMoods() {
        #expect(QuotaVerdict.make(info(used: 10, hoursElapsed: 72), name: "Claude").mood == .calm)
        #expect(QuotaVerdict.make(info(used: 100, hoursElapsed: 72), name: "Claude").mood == .empty)
        let old = QuotaVerdict.make(info(used: 50, hoursElapsed: 72, read: 30), name: "Claude")
        #expect(old.mood == .guess && old.badge == "Estimation")
    }

    @Test func theFirstToRunOutComesFirst() {
        let calm = info(used: 60, hoursElapsed: 150), fast = info(used: 80, hoursElapsed: 72), soon = info(used: 90, hoursElapsed: 2, window: "5 h")
        #expect(QuotaInfo.mostUrgent([calm, fast, soon])?.q.id == soon.q.id)
        #expect(QuotaInfo.mostUrgent([calm, fast])?.q.id == fast.q.id)
        let calmer = info(used: 10, hoursElapsed: 72)
        #expect(QuotaInfo.mostUrgent([calmer, calm])?.q.usedPercent == 60)
        #expect(QuotaInfo.mostUrgent([]) == nil)
    }

    @Test func lengths() {
        #expect(QuotaVerdict.spanHours(34 * 3600) == "34 h")
        #expect(QuotaVerdict.spanHours(71.6 * 3600) == "72 h")
    }
}
