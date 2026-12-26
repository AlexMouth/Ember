import Foundation
import Testing
@testable import Ember

struct LongConversationTests {
    @Test func sessionsKnowTheirLastContextAndMessageCost() {
        // The context grows message after message, so the last ones cost more.
        let entries = (0..<8).map { i in
            Entry(key: "k\(i)", ts: Double(i * 60), model: "claude-sonnet-4-5", project: "p",
                  input: 10, output: 100, cacheRead: 20_000 * (i + 1), cacheWrite: 0, session: "s")
        }
        let s = SessionInfo.all(from: entries).first
        #expect(s?.context == 10 + 160_000)
        let last = s?.lastCost ?? 0, early = s?.earlyCost ?? 0
        #expect(last > early)
        #expect(abs((s?.cost ?? 0) - SessionInfo.all(from: entries).first!.cost) < 1e-9)
    }

    @Test func longnessFollowsTheChosenLimit() {
        var s = SessionInfo(id: "a", projectKey: "p", project: "p", model: "m", start: Date(timeIntervalSince1970: 0),
                            last: Date(timeIntervalSince1970: 60), messages: 40, tokens: 1, cost: 1, active: 60)
        #expect(!LongConversation.isLong(s, limit: 150))  // an older saved scan knows no size
        s.context = 160_000
        #expect(LongConversation.isLong(s, limit: 150))
        #expect(!LongConversation.isLong(s, limit: 200))
        #expect(!LongConversation.isLong(s, limit: 0))
    }

    @Test func costGrowthIsToldOnlyWhenClear() {
        var s = SessionInfo(id: "a", projectKey: "p", project: "p", model: "m", start: Date(timeIntervalSince1970: 0),
                            last: Date(timeIntervalSince1970: 60), messages: 40, tokens: 1, cost: 1, active: 60,
                            context: 180_000, lastCost: 0.24, earlyCost: 0.06)
        #expect(LongConversation.times(s) == 4)
        #expect(LongConversation.timesText(4) == "×4")
        #expect(LongConversation.timesText(2.5) == "×2.5")
        #expect(LongConversation.timesText(12.4) == "×12")
        s.earlyCost = 0.2
        #expect(LongConversation.times(s) == nil)
        s.earlyCost = nil
        #expect(LongConversation.times(s) == nil)
    }

    @Test func oldSavedSessionsStillLoad() throws {
        let old = #"{"id":"a","projectKey":"p","project":"p","model":"m","start":0,"last":60,"messages":3,"tokens":9,"cost":1,"active":60,"provider":"claude"}"#
        let s = try JSONDecoder().decode(SessionInfo.self, from: Data(old.utf8))
        #expect(s.context == nil && s.lastCost == nil)
    }
}
