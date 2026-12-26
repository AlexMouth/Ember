import Foundation
import Testing

@testable import Ember

@Suite struct SessionPinsTests {
    private func session(_ id: String) -> SessionInfo {
        SessionInfo(id: id, projectKey: "/w", project: "w", model: "m", start: .distantPast, last: .distantPast, messages: 1, tokens: 1, cost: 1,
                    active: 1, provider: "claude")
    }

    @Test func pinnedConversationsComeFirstInTheSameOrder() {
        let all = ["a", "b", "c", "d"].map(session)
        #expect(SessionPins.first(all, pins: ["d", "b", "gone"]).map(\.id) == ["b", "d", "a", "c"])
        #expect(SessionPins.first(all, pins: []).map(\.id) == ["a", "b", "c", "d"])
    }

    @Test func aPinTogglesAndTheOldestLeavesWhenFull() {
        var saved = SessionPins.toggle("a", in: "")
        saved = SessionPins.toggle("b", in: saved)
        #expect(SessionPins.list(SessionPins.toggle("a", in: saved)) == ["b"])
        for i in 0..<SessionPins.max { saved = SessionPins.toggle("n\(i)", in: saved) }
        #expect(SessionPins.list(saved).count == SessionPins.max && !SessionPins.list(saved).contains("a"))
    }
}
