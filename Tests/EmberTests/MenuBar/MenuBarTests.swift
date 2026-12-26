import Foundation
import Testing

@testable import Ember

@Suite struct MenuBarTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    /// `left`: hours before the reset. `age`: seconds since the last reading.
    private func info(_ label: String, used: Double, left: Double = 2, age: Double = 60) -> QuotaInfo {
        let reset = now.addingTimeInterval(left * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"),
                         samples: [QuotaSample(provider: "claude", label: label, t: now.timeIntervalSince1970 - age, used: used,
                                               resets: reset.timeIntervalSince1970, src: "live")], now: now)
    }

    private func make(_ infos: [QuotaInfo], mode: String = "auto", tint: Bool = true, gauge: Bool = true) -> MenuBarState {
        .make(mode: mode, tint: tint, gauge: gauge, provider: "Claude Code", infos: infos, cost: "$4")
    }

    @Test func textColorAndGaugeFollowTheMostCriticalWindow() {
        let session = make([info("5 h", used: 96), info("7 j", used: 40)])
        #expect(session.text == "5 h · 4 %" && session.level == 2 && session.step == 1 && !session.dimmed)
        #expect(session.description == "Ember, Claude Code, Session 5 h : 4 % de quota restant")
        let week = make([info("5 h", used: 10), info("7 j", used: 85)])
        #expect(week.text == "7 j · 15 %" && week.level == 1 && week.step == 3)
        #expect(make([info("7 j", used: 40)]).text == "7 j · 60 %")
    }

    @Test func shortestWindowWinsTies() {
        for infos in [[info("5 h", used: 50), info("7 j", used: 50)], [info("7 j", used: 50), info("5 h", used: 50)]] {
            #expect(MenuBarState.tightest(infos)?.q.label == "5 h")
        }
        // Above the limit is still 0 % left.
        #expect(MenuBarState.tightest([info("7 j", used: 104), info("5 h", used: 100)])?.q.label == "5 h")
    }

    @Test func endedWindowsAreIgnored() {
        #expect(make([info("5 h", used: 100, left: 0), info("7 j", used: 40)]).text == "7 j · 60 %")
        #expect(make([info("5 h", used: 100, left: -1)]) == MenuBarState(text: "$4"))
    }

    @Test func oldReadingIsMarkedButStillCounts() {
        let old = make([info("5 h", used: 90, age: 1801), info("7 j", used: 40)])
        #expect(old.text == "5 h · 10 % ?" && old.level == 1 && old.dimmed)
        #expect(old.description.contains("10 % de quota restant, relevé du "))
        // A plain icon says nothing about the quota: nothing to fade.
        #expect(!make([info("5 h", used: 90, age: 1801)], tint: false, gauge: false).dimmed)
        #expect(!make([info("5 h", used: 90, age: 1800)]).dimmed)
    }

    @Test func modes() {
        let infos = [info("5 h", used: 90)]
        #expect(make(infos, mode: "quota").text == "5 h · 10 %")
        #expect(make(infos, mode: "cost").text == "$4")
        #expect(make(infos, mode: "icon").text == "")
        #expect(make(infos, mode: "icon").level == 1)
        #expect(make([], mode: "auto") == MenuBarState(text: "$4"))
        #expect(make([], mode: "quota") == MenuBarState(text: "—"))
        let plain = make(infos, tint: false, gauge: false)
        #expect(plain.level == nil && plain.step == nil && plain.gauge == nil)
    }

    /// VoiceOver must get the new percentage even when neither the icon nor the text changes.
    @Test func descriptionChangesOnItsOwn() {
        let a = make([info("5 h", used: 50)], mode: "icon"), b = make([info("5 h", used: 51)], mode: "icon")
        #expect(a.text == b.text && a.level == b.level && a.step == b.step)
        #expect(a != b && a.description != b.description)
    }

    @Test func nextChangeIsTheFirstUpcomingOne() {
        let i = info("5 h", used: 50, left: 2, age: 600)
        #expect(i.staleAt == now.addingTimeInterval(1200))
        #expect(QuotaMath.nextChange([i], estimate: nil, now: now) == i.staleAt)
        // Already old: only the end of the window is left.
        #expect(QuotaMath.nextChange([info("5 h", used: 50, age: 4000)], estimate: nil, now: now) == now.addingTimeInterval(7200))
        let estimate = SessionEstimate(used: 10, resetsAt: now.addingTimeInterval(300))
        #expect(QuotaMath.nextChange([i], estimate: estimate, now: now) == estimate.resetsAt)
        #expect(QuotaMath.nextChange([], estimate: nil, now: now) == nil)
        var log = i.q
        log.source = "journal local"
        #expect(QuotaInfo(q: log, samples: i.samples, now: now).staleAt == nil)
    }
}
