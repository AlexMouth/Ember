import Foundation
import Testing

@testable import Ember

@Suite struct SessionMarksTests {
    private let id = "0b0e7c2e-1111-4222-8333-444455556666"

    private func time(_ n: Int) -> String { String(format: "2026-12-01T10:%02d:00.000Z", n) }
    private func answer(_ n: Int, input: Int = 1000, output: Int = 100, agent: String? = nil, blocks: String = "") -> String {
        let side = agent.map { #""isSidechain":true,"agentId":"\#($0)","# } ?? ""
        return #"{"type":"assistant",\#(side)"timestamp":"\#(time(n))","sessionId":"\#(id)","cwd":"/w/site","requestId":"r\#(n)","message":{"id":"m\#(n)","model":"claude-sonnet-4-5","content":[\#(blocks)],"usage":{"input_tokens":\#(input),"output_tokens":\#(output)}}}"# + "\n"
    }
    private func call(_ t: String, _ name: String) -> String { #"{"type":"tool_use","id":"\#(t)","name":"\#(name)","input":{"file":"a"}}"# }
    private func result(_ n: Int, _ t: String, _ content: String, agent: String? = nil) -> String {
        let side = agent.map { #""isSidechain":true,"agentId":"\#($0)","# } ?? ""
        return #"{"type":"user",\#(side)"timestamp":"\#(time(n))","sessionId":"\#(id)","message":{"content":[{"type":"tool_result","tool_use_id":"\#(t)","content":\#(content)}]}}"# + "\n"
    }
    private func compact(_ n: Int) -> String {
        #"{"type":"system","subtype":"compact_boundary","uuid":"u\#(n)","timestamp":"\#(time(n))","sessionId":"\#(id)","compactMetadata":{"trigger":"auto","preTokens":160000,"postTokens":30000}}"# + "\n"
    }
    private func text(_ characters: Int) -> String { "\"" + String(repeating: "x", count: characters) + "\"" }

    private func read(_ log: String) -> (entries: [Entry], note: SessionNote?, session: SessionInfo?) {
        var es = ClaudeCode.parse(data: Data(log.utf8), titlesOf: id)
        var notes = SessionTitle.take(from: &es)
        SessionMarks.take(from: &es, into: &notes)
        return (es, notes[id], SessionInfo.all(from: es, provider: "claude", names: ProjectNames(es.map { $0.dir ?? $0.project }), notes: notes).first)
    }

    @Test func summariesAreNeverCountedAsUsageAndShowTheirEffect() throws {
        let r = read(answer(1, input: 100_000) + answer(2, input: 100_000) + compact(3) + answer(4, input: 10_000) + answer(5, input: 10_000))
        #expect(r.entries.count == 4 && r.note?.summaries.count == 1)
        let s = try #require(r.session?.summaries?.first)
        #expect(s.after == 2 && s.costBefore > s.costAfter * 5)
        #expect(r.session?.messages == 4)
        #expect(AutoSummary.sentence([]) == nil && AutoSummary.sentence([s]) != nil)
    }

    @Test func aSummaryWithNothingAfterIsNotShown() {
        #expect(read(answer(1) + compact(2)).session?.summaries == nil)
        #expect(read(compact(1) + answer(2)).session?.summaries == nil)
    }

    @Test func subAgentsCountInTheTotalButNotInTheCurve() throws {
        let s = try #require(read(answer(1) + answer(2, input: 90_000, agent: "a") + answer(3, input: 90_000, agent: "b") + answer(4)).session)
        #expect(s.agents == 2 && s.agentMessages == 2 && s.messages == 4 && s.mainMessages == 2)
        #expect(s.curve?.count == 2 && s.context == 1000)
        #expect(try #require(s.agentCost) > s.cost * 0.9 && s.agentCost! < s.cost)
        #expect(SessionCurve.agents(s) != nil)
        #expect(read(answer(1)).session?.agents == nil)
    }

    @Test func bothHalvesOfAToolCallAreJoinedEvenWhenReadApart() throws {
        let first = answer(1, blocks: call("t1", "Read")), second = result(2, "t1", text(4000))
        let whole = try #require(read(first + second).note?.tools.first)
        #expect(whole.model == "read" && whole.input == 1000 && whole.output > 0)
        // The log is read in two times, and its last line twice.
        let a = ClaudeCode.parse(data: Data(first.utf8), titlesOf: id), b = ClaudeCode.parse(data: Data((first + second).utf8), titlesOf: id)
        for merged in [ClaudeCode.merge(a, b), ClaudeCode.merge(b, a)] {
            let t = merged.filter { $0.key.hasPrefix(SessionMarks.tool) }
            #expect(t.count == 1 && t[0].model == "read" && t[0].input == 1000)
        }
    }

    @Test func anImageCountsForItsTokensNotItsSize() {
        let image: [String: Any] = ["type": "image", "source": ["data": String(repeating: "A", count: 900_000)]]
        #expect(SessionMarks.tokens([image]) == SessionMarks.imageTokens)
        #expect(SessionMarks.tokens(nil) == 0 && SessionMarks.tokens("abcd") == 1)
    }

    @Test func aToolIsPaidAgainByEachMessageUntilASummary() throws {
        let start = answer(1, input: 2000, blocks: call("t1", "Read")) + result(2, "t1", text(40_000)) + answer(3, input: 12_000)
        let once = try #require(read(start).session?.tools?["read"])
        let twice = try #require(read(start + answer(4, input: 12_000)).session?.tools?["read"])
        #expect(twice > once * 1.8 && once > 0)
        let cut = try #require(read(start + compact(4) + answer(5, input: 12_000)).session?.tools?["read"])
        #expect(abs(cut - once) < once * 0.01)
    }

    @Test func toolsNeverWeighMoreThanTheConversation() throws {
        let s = try #require(read(answer(1, input: 10, output: 1, blocks: call("t1", "Bash")) + result(2, "t1", text(4_000_000)) + answer(3, input: 10, output: 1)).session)
        #expect(try #require(s.tools).values.reduce(0, +) <= s.cost * 1.000001)
        #expect(ToolCost.rows([s]).reduce(0) { $0 + $1.share } <= 1.000001)
    }

    @Test func aSubAgentKeepsItsToolsToItself() throws {
        let log = answer(1, blocks: call("t1", "Read")) + result(2, "t1", text(40_000), agent: "a") + answer(3, input: 12_000)
        #expect(try #require(read(log).session).cost > 0)
        let apart = answer(1, agent: "a", blocks: call("t1", "Read")) + result(2, "t1", text(40_000), agent: "a") + answer(3, input: 12_000)
        #expect((read(apart).session?.tools?["read"] ?? 0) < 0.001)
    }

    @Test func toolsAreGatheredByFamily() {
        #expect(ToolFamily.key("Edit") == ToolFamily.key("Write"))
        #expect(ToolFamily.key("mcp__Claude_Browser__navigate") == "mcp:Claude_Browser")
        #expect(ToolFamily.name("mcp:Claude_Browser").hasSuffix("Claude Browser"))
        #expect(!ToolFamily.name("mcp:0b0e7c2e-1111-4222-8333-444455556666").contains("1111"))
        #expect(ToolFamily.name("Skill") == "Skill")
    }

    @Test func smallToolsArePutTogether() {
        var s = SessionInfo(id: "a", projectKey: "/w", project: "w", model: "m", start: .distantPast, last: .distantPast, messages: 1, tokens: 1, cost: 100,
                            active: 1, provider: "claude")
        s.tools = Dictionary(uniqueKeysWithValues: (1...12).map { ("T\($0)", Double($0)) })
        let rows = ToolCost.rows([s])
        #expect(rows.count == ToolCost.shown + 1 && rows.first?.id == "T12" && rows.last?.id == ToolCost.other)
        #expect(rows.last?.cost == 10.0)
        s.tools = nil
        #expect(ToolCost.rows([s]).isEmpty)
    }

    @Test func smallSharesAreNotShownAsNothing() {
        #expect(smallPct(0.05, short: true) == "< " + pct(1))
        #expect(smallPct(0) == pct(0))
        #expect(smallPct(0.7) == pct(1))
    }

    @Test func manySummariesBecomeTicks() {
        let one = AutoSummary(after: 3, costBefore: 1, costAfter: 1)
        #expect(!AutoSummary.crowded(Array(repeating: one, count: 15)))
        #expect(AutoSummary.crowded(Array(repeating: one, count: 16)))
    }
}
