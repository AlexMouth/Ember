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

@Suite struct CollapsedSectionsTests {
    @Test func toggleTwiceGivesBackTheSameChoice() {
        let one = CollapsedSections.toggled("sessions", in: "models")
        #expect(one == "models,sessions")
        #expect(CollapsedSections.toggled("sessions", in: one) == "models")
        #expect(CollapsedSections.toggled("models", in: "models") == "")
    }

    @Test func readsAWholeNameOnly() {
        #expect(CollapsedSections.contains("tools", in: " tools ,, models"))
        #expect(!CollapsedSections.contains("tool", in: "tools"))
        #expect(!CollapsedSections.contains("tools", in: ""))
    }

    @Test func choiceIsPartOfTheSettingsBackup() {
        #expect(SettingsBackup.keys.contains(CollapsedSections.key))
    }
}

@Suite struct TipPlacementTests {
    let area = CGSize(width: 400, height: 220), tip = CGSize(width: 130, height: 60)

    @Test func sitsRightOfThePointer() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 100, y: 110), tip: tip, in: area) == CGPoint(x: 114, y: 80))
    }

    @Test func flipsNearTheRightEdge() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 380, y: 110), tip: tip, in: area) == CGPoint(x: 236, y: 80))
    }

    @Test func neverLeavesTheChart() {
        for x in stride(from: 0.0, through: 400, by: 20) {
            for y in stride(from: 0.0, through: 220, by: 20) {
                let o = TipPlacement.origin(pointer: CGPoint(x: x, y: y), tip: tip, in: area)
                #expect(o.x >= 0 && o.x + tip.width <= area.width && o.y >= 0 && o.y + tip.height <= area.height)
            }
        }
        // Wider than the chart: starts at the left edge.
        #expect(TipPlacement.origin(pointer: CGPoint(x: 50, y: 0), tip: tip, in: CGSize(width: 90, height: 40)) == .zero)
    }

    @Test func staysAtTheTopWhenMotionIsReduced() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 100, y: 200), tip: tip, in: area, followsY: false).y == 0)
    }
}
