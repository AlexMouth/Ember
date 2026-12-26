import Foundation
import Testing

@testable import Ember

@Suite struct QuotaAlertTests {
    /// On a minute boundary: one second earlier is another minute.
    private let reset = 1_000_020.0
    private var now: Date { Date(timeIntervalSince1970: reset - 3600) }

    private func window(_ used: Double, reset: Double? = nil, label: String = "5 h", provider: String = "claude") -> QuotaWindow {
        QuotaWindow(provider: provider, label: label, usedPercent: used,
                    resetsAt: Date(timeIntervalSince1970: reset ?? self.reset), source: "live")
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], threshold: Int = 20, full: Bool = true,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        due(quotas, sent: sent, .init(threshold: threshold, full: full), now: now)
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], _ wanted: QuotaAlert.Wanted,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        let now = now ?? self.now
        return QuotaAlert.due(quotas.map { QuotaInfo(q: $0, samples: [], now: now) }, sent: sent, wanted: wanted, now: now)
    }

    @Test func aQuotaIsBackAfterItsLimitOnly() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        #expect(due([window(99)], back).sent.isEmpty)
        let blocked = due([window(100)], back)
        #expect(blocked.alerts.isEmpty && blocked.sent == ["claude|5 h@16667?"])
        // Still blocked, a moving reset time, rounding, or a reading missing before the reset.
        for q in [[window(100)], [window(100, reset: reset + 61)], [window(98)], []] {
            let r = due(q, sent: blocked.sent, back)
            #expect(r.alerts.isEmpty && r.sent == blocked.sent)
        }
        // At the reset, with or without a new window, or earlier if the provider gives it back.
        for (q, t) in [([], later), ([window(3, reset: reset + 18_000)], later), ([window(0)], now)] {
            let r = due(q, sent: blocked.sent, back, now: t)
            #expect(r.alerts.map(\.kind) == [.back] && r.alerts.first?.q.provider == "claude" && r.alerts.first?.q.label == "5 h")
            #expect(r.sent == blocked.sent)  // until macOS takes it
        }
        // Much later than the reset, but still within the delay.
        #expect(due([], sent: blocked.sent, back, now: later.addingTimeInterval(QuotaAlert.backFor - 60)).alerts.count == 1)
        for (wanted, t) in [(back, later.addingTimeInterval(QuotaAlert.backFor)), (QuotaAlert.Wanted(full: true), now)] {
            let r = due([], sent: blocked.sent, wanted, now: t)
            #expect(r.alerts.isEmpty && r.sent.isEmpty)
        }
    }

    @Test func aQuotaIsNotBackWhileAnotherWindowBlocks() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        let week = window(100, reset: reset + 86_400, label: "7 j")
        let sent = due([window(100), week, window(100, provider: "codex")], back).sent
        #expect(sent.count == 3)
        let r = due([week], sent: sent, back, now: later)
        #expect(r.alerts.map(\.q.provider) == ["codex"])
        #expect(r.sent == ["claude|7 j@18107?", "codex|5 h@16667?"])
        // Both end together: one notification.
        let both = due([window(100), window(100, label: "7 j")], back).sent
        let one = due([], sent: both, back, now: later)
        #expect(one.alerts.count == 1 && one.sent.count == 1)
    }

    @Test func runningOutIsToldOncePerWindow() {
        let wanted = QuotaAlert.Wanted(runOut: true)
        // 2 h into a 5 h window: 60 % used lasts 3 h 20 min.
        let t = Date(timeIntervalSince1970: reset - 3 * 3600)
        let r = due([window(60)], wanted, now: t)
        #expect(r.alerts.map(\.kind) == [.runOut] && r.sent == ["claude5 h@16667~"])
        #expect(abs(r.alerts[0].runsOutAt!.timeIntervalSince1970 - (reset - 6000)) < 1)
        #expect(due([window(70, reset: reset + 1)], sent: r.sent, wanted, now: t).alerts.isEmpty)
        #expect(due([window(39)], wanted, now: t).alerts.isEmpty)
        #expect(due([window(60)], wanted, now: Date(timeIntervalSince1970: reset - 4.5 * 3600)).alerts.isEmpty)  // too early
        #expect(due([window(60)], .init(threshold: 20, full: true, back: true), now: t).alerts.isEmpty)  // off
        #expect(due([window(100)], wanted, now: t).alerts.isEmpty)
        // The low alert says it all.
        #expect(due([window(85)], .init(threshold: 20, runOut: true), now: t).alerts.map(\.kind) == [.low])
        let stale = QuotaInfo(q: window(60), samples: [QuotaSample(provider: "claude", label: "5 h", t: t.timeIntervalSince1970 - 3600,
                                                                   used: 60, resets: reset, src: "live")], now: t)
        #expect(QuotaAlert.due([stale], sent: [], wanted: wanted, now: t).alerts.isEmpty)
    }

    @Test func theBudgetForecastNeedsAFewDaysAndABudgetLeft() {
        #expect(Store.willExceed(100, spent: 30, projection: 150, day: 5))
        #expect(!Store.willExceed(100, spent: 30, projection: 150, day: 4))
        #expect(!Store.willExceed(100, spent: 30, projection: 100, day: 20))
        #expect(!Store.willExceed(100, spent: 100, projection: 150, day: 20))
    }

    @Test func aMovingResetTimeDoesNotAlertTwice() {
        let first = due([window(85)])
        #expect(first.alerts.map(\.id) == ["claude5 h@16667"])
        for moved in [reset - 1, reset + 1.5, reset + 61, reset - 61] {
            let again = due([window(86, reset: moved)], sent: first.sent)
            #expect(again.alerts.isEmpty && again.sent == first.sent)
        }
        // Keys saved by earlier versions have the same format.
        #expect(due([window(85)], sent: ["claude5 h@16666"]).alerts.isEmpty)
    }

    @Test func aNewWindowAlertsAgain() {
        let sent = due([window(85)]).sent
        let next = due([window(85, reset: reset + 5 * 3600)], sent: sent, now: Date(timeIntervalSince1970: reset + 60))
        #expect(next.alerts.count == 1)
    }

    @Test func thresholdAndLimitAlertOnceEach() {
        let low = due([window(85)])
        let full = due([window(100)], sent: low.sent)
        #expect(full.alerts.map(\.kind) == [.full] && full.alerts.first?.id.hasSuffix("!") == true)
        #expect(due([window(100, reset: reset - 1)], sent: full.sent).alerts.isEmpty)
        #expect(due([window(79)]).alerts.isEmpty)
        #expect(due([window(80)]).alerts.count == 1)
    }

    @Test func windowsAndProvidersAreSeparate() {
        let all = [window(85), window(85, label: "7 j"), window(85, provider: "codex")]
        let first = due(all)
        #expect(first.alerts.count == 3)
        #expect(due(all, sent: first.sent).alerts.isEmpty)
        #expect(due(all, sent: due([window(85)]).sent).alerts.map(\.q) == Array(all.dropFirst()))
    }

    @Test func switchedOffAlertsAreNotRemembered() {
        let off = due([window(85)], threshold: 0)
        #expect(off.alerts.isEmpty && off.sent.isEmpty)
        #expect(due([window(100)], full: false).alerts.isEmpty)
        #expect(due([window(100)], threshold: 0).alerts.count == 1)
    }

    @Test func endedOrUndatedWindowsDoNotAlert() {
        var undated = window(85)
        undated.resetsAt = nil
        #expect(due([window(85, reset: now.timeIntervalSince1970), undated]).alerts.isEmpty)
    }

    @Test func aWeeklyAlertOutlivesManySessions() {
        let week = window(85, reset: reset + 7 * 86_400, label: "7 j")
        var sent: [String] = [], weekly = 0, sessions = 0
        // 33 sessions with two alerts each: more than the 40 entries kept before.
        for n in 0..<33 {
            let end = reset + Double(n) * 5 * 3600, t = Date(timeIntervalSince1970: end - 600)
            for used in [85.0, 100] {
                let r = due([window(used, reset: end), week], sent: sent, now: t)
                sent = r.sent
                weekly += r.alerts.filter { $0.q.label == "7 j" }.count
                sessions += r.alerts.filter { $0.q.label == "5 h" }.count
            }
        }
        #expect(weekly == 1 && sessions == 66)
        #expect(sent.count == 3)  // the weekly one and the two of the current session
    }

    @Test func oldAndUnreadableEntriesAreDropped() {
        #expect(due([], sent: ["claude5 h@1", "n'importe quoi", "claude5 h@16667!"]).sent == ["claude5 h@16667!"])
    }
}
