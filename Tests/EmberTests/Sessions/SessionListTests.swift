import Foundation
import Testing

@testable import Ember

@Suite struct SessionListTests {
    @Test func sessionsTouchingThePeriodAreKept() throws {
        func s(_ id: String, _ start: String, _ last: String, _ key: String) throws -> SessionInfo {
            SessionInfo(id: id, projectKey: key, project: "p", model: "m", start: try #require(Day.date(start)),
                        last: try #require(Day.date(last)).addingTimeInterval(86_399), messages: 1, tokens: 1, cost: 1, active: 0)
        }
        let list = [try s("new", "2026-05-06", "2026-05-06", "/a"), try s("over", "2026-05-01", "2026-05-03", "/a"),
                    try s("old", "2026-05-01", "2026-05-01", "/b")]
        func ids(_ f: UsageFilter) -> [String] { SessionInfo.matching(list, f).map(\.id) }
        #expect(ids(UsageFilter()) == ["new", "over", "old"])
        #expect(ids(UsageFilter(from: "2026-05-03")) == ["new", "over"])
        #expect(ids(UsageFilter(from: "2026-05-02", to: "2026-05-05")) == ["over"])
        #expect(ids(UsageFilter(to: "2026-05-01")) == ["over", "old"])
        #expect(ids(UsageFilter(model: "other", project: "/b")) == ["old"])
    }

    func s(_ id: String, _ project: String, _ model: String = "claude-opus-4-5", last: Double = 0, tokens: Int = 0,
           cost: Double = 0, active: Double = 0) -> SessionInfo {
        SessionInfo(id: id, projectKey: project, project: project, model: model, start: Date(timeIntervalSince1970: 0),
                    last: Date(timeIntervalSince1970: last), messages: 1, tokens: tokens, cost: cost, active: active)
    }

    @Test func sessionsAreSortedThenTheMostRecentFirst() {
        let list = [s("a", "p", last: 1, tokens: 5, cost: 2, active: 60), s("b", "p", last: 2, tokens: 9, cost: 2, active: 30),
                    s("c", "p", last: 3, tokens: 1, cost: 7, active: 60), s("d", "p", last: 3, tokens: 1, cost: 1, active: 10)]
        func ids(_ sort: SessionSort) -> String { sort.sorted(list).map(\.id).joined() }
        #expect(ids(.recent) == "dcba")
        #expect(ids(.cost) == "cbad")
        #expect(ids(.active) == "cabd")
        #expect(ids(.tokens) == "badc")
    }

    @Test func everyWordIsSearchedInTheProjectOrTheModel() {
        let list = [s("a", "Café"), s("b", "cafe-api", "claude-sonnet-4-5"), s("c", "")]
        func ids(_ query: String) -> String { SessionInfo.search(list, query).map(\.id).joined() }
        #expect(ids("") == "abc" && ids("  ") == "abc")
        #expect(ids("CAFE") == "ab")
        #expect(ids(" sonnet  café ") == "b")   // one word in the model, the other in the project
        #expect(ids("sans projet") == "c")
        #expect(ids("café rien").isEmpty)
    }

    @Test func anotherOrderOrSearchShowsTheFirstRowsAgain() {
        let list = SessionListState()
        list.count = 45
        list.sort = .cost
        #expect(list.count == ListLength.start)
        list.count = 45
        list.query = " "
        #expect(list.count == ListLength.start && !list.isSearching)
        list.count = 45
        list.query = " "   // same text: a field can write it again
        #expect(list.count == 45)
    }
}
