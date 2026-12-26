import Foundation
import Testing
@testable import Ember

@Suite struct ReadabilityTests {
    @Test func shortModelNames() {
        for (id, name) in [("claude-opus-5-6", "Opus 5.6"), ("claude-sonnet-5", "Sonnet 5"), ("claude-haiku-5-5", "Haiku 5.5"),
                           ("claude-sonnet-4-5-20250929", "Sonnet 4.5"), ("claude-3-5-sonnet-20241022", "Sonnet 3.5"),
                           ("anthropic/claude-opus-5-6", "Opus 5.6"), ("gpt-5", "GPT-5"), ("gpt-5.6-terra", "GPT-5.6 Terra"),
                           ("gemini-3-flash-preview", "Gemini 3 Flash Preview"), ("codex-auto-review", "codex-auto-review"), ("", "")] {
            #expect(modelName(id) == name)
        }
    }

    @Test func temporaryFoldersShareOneProject() {
        let base = "/Users/a/Library/Application Support/Claude/scratch-workspaces/x/y/"
        let one = base + "scratch-2026-10-10-6fdc6d", two = base + "scratch-2026-10-19-a88a25", inside = two + "/nudge-saver"
        let names = ProjectNames([one, two, inside, "/Users/a/Dev/Ember"])
        #expect(names.resolve(one, provider: "claude") == ProjectNames.temporary)
        #expect(names.resolve(two, provider: "claude") == ProjectNames.temporary)
        #expect(names.resolve(ProjectNames.temporary, provider: "claude") == ProjectNames.temporary)
        #expect(names.label(ProjectNames.temporary) == "Sessions sans projet")
        #expect(names.resolve(inside, provider: "claude") == inside)
        #expect(names.label(inside) == "nudge-saver")
        #expect(names.resolve("/Users/a/Dev/scratch-pad", provider: "claude") == "/Users/a/Dev/scratch-pad")
    }

    @Test func bigRisesAreSaidInTimes() {
        #expect(HomeSummary.sentence(month: 1088, lastMonth: 100, projection: 1200, budget: 0).contains("11 fois plus"))
        #expect(HomeSummary.sentence(month: 150, lastMonth: 100, projection: 200, budget: 0).contains("50 % de plus"))
    }
}
