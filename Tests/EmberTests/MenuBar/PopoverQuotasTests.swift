import CoreGraphics
import Foundation
import Testing

@testable import Ember

@Suite struct PopoverQuotasTests {
    @Test func mostUsedAIComesFirst() {
        let q = PopoverQuotas(levels: ["claude": 40, "codex": 92, "gemini": 10], preferred: "claude")
        #expect(q.hero == "codex")
        #expect(q.lines == ["claude", "gemini"])
        #expect(q.hidden.isEmpty)
    }

    @Test func atMostThreeAreVisible() {
        let q = PopoverQuotas(levels: ["a": 50, "b": 40, "c": 30, "d": 20, "e": 10], preferred: "e")
        #expect([q.hero].compactMap { $0 } + q.lines == ["a", "b", "c"])
        #expect(q.hidden == ["d", "e"])
    }

    @Test func tieGoesToTheMenuBarAIThenTheAlphabet() {
        #expect(PopoverQuotas(levels: ["claude": 30, "codex": 30, "gemini": 30], preferred: "gemini")
            == PopoverQuotas(levels: ["gemini": 30, "codex": 30, "claude": 30], preferred: "gemini"))
        let q = PopoverQuotas(levels: ["claude": 30, "codex": 30, "gemini": 30], preferred: "gemini")
        #expect(q.hero == "gemini")
        #expect(q.lines == ["claude", "codex"])
    }

    @Test func unknownLevelNeverTakesTheLead() {
        let q = PopoverQuotas(levels: ["claude": nil, "codex": 0], preferred: "claude")
        #expect(q.hero == "codex")
        #expect(q.lines == ["claude"])
        #expect(PopoverQuotas(levels: ["claude": nil], preferred: "claude").hero == "claude")
        #expect(PopoverQuotas(levels: [:], preferred: "claude").hero == nil)
    }

    @Test func tightestWindowIgnoresUnknownOnes() {
        let rows = [QuotaRow(id: "5h", title: "5 h", used: nil, reset: ""), QuotaRow(id: "7d", title: "7 j", used: 20, reset: ""),
                    QuotaRow(id: "m", title: "mois", used: 60, reset: "")]
        #expect(QuotaRow.tightest(rows)?.id == "m")
        #expect(QuotaRow.tightest([rows[0]]) == nil)
        #expect(rows[0].percentText == "—")
    }
}
