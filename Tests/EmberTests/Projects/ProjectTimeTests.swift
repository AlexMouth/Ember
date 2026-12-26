import Foundation
import Testing

@testable import Ember

@Suite struct ProjectTimeTests {
    func s(_ project: String, _ spells: [Double]?, provider: String = "claude") -> SessionInfo {
        var s = SessionInfo(id: UUID().uuidString, projectKey: project, project: project, model: "m", start: .distantPast,
                            last: .distantPast, messages: 1, tokens: 1, cost: 1, active: 0, provider: provider)
        s.spells = spells.map { [project: $0] }
        return s
    }

    func spells(_ ts: [Double]) -> [Double] { ProjectTime.spells(ts.map { ($0, "/a") })["/a"] ?? [] }

    @Test func aBreakOfTenMinutesSplitsTheSpells() {
        #expect(spells([]).isEmpty)
        #expect(spells([100]).isEmpty)
        #expect(spells([1199, 0, 300, 599]) == [0, 599])  // exactly ten minutes is a break
        #expect(spells([0, 599, 5000, 9000, 9060]) == [0, 599, 9000, 9060])
    }

    @Test func spellsAddUpToTheActiveTime() {
        let ts: [Double] = [0, 599, 1198, 300, 300, 3_000_000, 3_000_060, 9_000_000]
        let all = ProjectTime.spells(ts.enumerated().map { ($1, $0 % 2 == 0 ? "/a" : "/b") }).values
        let sum = all.reduce(0) { t, s in stride(from: 0, to: s.count, by: 2).reduce(t) { $0 + s[$1 + 1] - s[$1] } }
        #expect(sum == SessionInfo.activeTime(ts))
    }

    @Test func aConversationThatChangesFolderSharesItsTime() {
        let got = ProjectTime.spells([(0, "/a"), (100, "/a"), (250, "/b"), (300, "/b"), (400, "/a")])
        #expect(got == ["/a": [0, 100, 300, 400], "/b": [100, 300]])
        let entries = [(0.0, "/x/a"), (100, "/x/a"), (250, "/x/b"), (300, "/x/b")].map { ts, dir in
            Entry(key: "\(ts)", ts: ts, model: "claude-opus-5-5", project: "p", input: 1, output: 1, cacheRead: 0, cacheWrite: 0, session: "s", dir: dir)
        }
        let list = SessionInfo.all(from: entries)
        #expect(list.count == 1 && list[0].active == 300)
        #expect(ProjectTime.byProject(list, UsageFilter()).values.sorted() == [100, 200])
    }

    @Test func conversationsAtTheSameTimeCountOnce() {
        let list = [s("/a", [0, 100, 500, 600]), s("/a", [50, 150]), s("/a", [60, 70], provider: "codex"), s("/b", [0, 40]), s("/c", nil)]
        #expect(ProjectTime.byProject(list, UsageFilter()) == ["/a": 250, "/b": 40])
        #expect(ProjectTime.byProject(list, UsageFilter(provider: "codex")) == ["/a": 10])
        // The page's project and model do not change the list.
        #expect(ProjectTime.byProject(list, UsageFilter(model: "x", project: "/b")) == ["/a": 250, "/b": 40])
    }

    @Test func onlyTheTimeInsideThePeriodCounts() throws {
        let midnight = try #require(Day.date("2026-05-02")).timeIntervalSince1970
        let next = try #require(Day.date("2026-05-03")).timeIntervalSince1970
        let list = [s("/a", [midnight - 100, midnight + 30]), s("/a", [next - 20, next + 500]), s("/old", [midnight - 900, midnight - 800])]
        #expect(ProjectTime.byProject(list, UsageFilter(from: "2026-05-02", to: "2026-05-02")) == ["/a": 50])
    }

    @Test func aSavedConversationWithoutSpellsIsStillRead() throws {
        let old = try JSONEncoder().encode(s("/a", nil))
        #expect(!String(decoding: old, as: UTF8.self).contains("spells"))
        #expect(try JSONDecoder().decode(SessionInfo.self, from: old).spells == nil)
    }
}
