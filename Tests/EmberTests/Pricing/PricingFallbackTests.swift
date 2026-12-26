import Foundation
import Testing

@testable import Ember

@Suite struct PricingFallbackTests {
    private func pricing(overrides: String?) throws -> (Pricing, URL) {
        let dir = try tempDir()
        let f = dir.appendingPathComponent("overrides.json")
        if let overrides { try Data(overrides.utf8).write(to: f) }
        return (Pricing(overridesPath: f.path), dir)
    }

    private func cost(_ p: Pricing, _ model: String, input: Int = 1_000_000, output: Int = 0) -> Double {
        p.cost(UsageRecord(provider: "t", model: model, project: "", day: "", input: input, output: output))
    }

    @Test func overrideWinsAndIsCaseInsensitive() throws {
        let (p, dir) = try pricing(overrides: #"{"My-Custom-Model": [2, 8, 0.5, 0], "claude-sonnet-4-5": [100, 0, 0, 0]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(abs(cost(p, "my-custom-model") - 2) < 1e-9)
        #expect(abs(cost(p, "my-custom-model", input: 0, output: 1_000_000) - 8) < 1e-9)
        #expect(p.isApproximate("my-custom-model") == false)
        #expect(abs(cost(p, "claude-sonnet-4-5") - 100) < 1e-9)
    }

    @Test func malformedOverridesAreIgnored() throws {
        let (p, dir) = try pricing(overrides: #"{"bad": [1, 2], "worse": "x"}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(p.lookup("bad") == nil)
        #expect(cost(p, "claude-sonnet-4-5") > 0)   // bundled table still loads
    }

    @Test func oneBadOverrideDoesNotHideTheOthers() throws {
        let (p, dir) = try pricing(overrides: #"{"Good": [1, 2, 3, 4], "a": [1, 2, 3], "b": [-1, 0, 0, 0], "c": [true, 0, 0, 0], "d": "x"}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(abs(cost(p, "good") - 1) < 1e-9)
        #expect(p.problems.count == 4 && p.problems.first?.hasPrefix("« a » ignoré") == true)
        for m in ["a", "b", "c", "d"] { #expect(p.lookup(m)?.source != .custom) }

        let url = dir.appendingPathComponent("overrides.json")
        for broken in ["{", "[1]", ""] {
            try Data(broken.utf8).write(to: url)
            p.reload()
            #expect(p.problems.count == 1 && p.lookup("good") == nil && cost(p, "claude-sonnet-4-5") > 0)
        }
        try Data(#"{"good": [5, 0, 0, 0]}"#.utf8).write(to: url)
        p.reload()
        #expect(p.problems.isEmpty && abs(cost(p, "good") - 5) < 1e-9)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        p.reload()
        #expect(p.problems.count == 1 && p.lookup("good") == nil)
        try FileManager.default.removeItem(at: url)
        p.reload()
        #expect(p.problems.isEmpty)
    }

    @Test func familyFallbackIsApproximate() throws {
        let (p, dir) = try pricing(overrides: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        let future = "claude-sonnet-99-preview"
        #expect(cost(p, future) > 0)
        #expect(p.isApproximate(future))
        #expect(!p.isApproximate("claude-sonnet-4-5"))
    }

    @Test func oneHourCacheWritesCostTwiceTheInput() throws {
        let (p, dir) = try pricing(overrides: #"{"mine": [4, 0, 0, 5], "free-writes": [4, 0, 0, 0]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        func cost(_ model: String, write: Int, oneHour: Int) -> Double {
            p.cost(UsageRecord(provider: "t", model: model, project: "", day: "", cacheWrite: write, cacheWrite1h: oneHour))
        }
        let m = 1_000_000
        #expect(abs(cost("mine", write: m, oneHour: 0) - 5) < 1e-9)
        #expect(abs(cost("mine", write: m, oneHour: m) - 8) < 1e-9)
        #expect(abs(cost("mine", write: 2 * m, oneHour: m) - 13) < 1e-9)
        #expect(cost("free-writes", write: m, oneHour: m) == 0)
        let input = p.cost(UsageRecord(provider: "t", model: "claude-sonnet-4-5", project: "", day: "", input: m))
        #expect(abs(cost("claude-sonnet-4-5", write: m, oneHour: m) - 2 * input) < 1e-9)
    }

    @Test func oneHourWritesAreReadSummedAndCountedOnce() throws {
        func line(_ id: String, _ cache: String) -> Substring {
            Substring(#"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","sessionId":"s","requestId":"r","message":{"id":"\#(id)","model":"claude-sonnet-4-5","usage":{"output_tokens":1,"cache_creation_input_tokens":100\#(cache)}}}"#)
        }
        let es = ClaudeCode.parse(lines: [
            line("mixed", #","cache_creation":{"ephemeral_5m_input_tokens":40,"ephemeral_1h_input_tokens":60}"#),
            line("absent", ""),
            line("too-big", #","cache_creation":{"ephemeral_1h_input_tokens":500}"#),
        ])
        let byKey = Dictionary(uniqueKeysWithValues: es.map { ($0.key, $0) })
        #expect(byKey["mixed|r"]?.cacheWrite1h == 60)
        #expect(byKey["absent|r"]?.cacheWrite == 100 && byKey["absent|r"]?.cacheWrite1h == nil)
        #expect(byKey["too-big|r"]?.cacheWrite1h == 100)

        let (recs, hours) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
        let r = try #require(recs.first)
        #expect(recs.count == 1 && r.cacheWrite == 300 && r.cacheWrite1h == 160 && r.totalTokens == 303)
        let total = Pricing.shared.cost(r)
        #expect(abs(hours.reduce(0) { $0 + $1.cost } - total) < 1e-9)
        #expect(abs((SessionInfo.all(from: es).first?.cost ?? 0) - total) < 1e-9)
    }

    @Test func lookupsAreStable() throws {
        let (p, dir) = try pricing(overrides: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        for m in ["gpt-5", "claude-opus-4-1-20250805", "gemini-2.5-pro", "nope-model"] {
            let a = p.lookup(m), b = p.lookup(m), fresh = Pricing(overridesPath: dir.appendingPathComponent("none").path).lookup(m)
            #expect(a?.price == b?.price && a?.approximate == b?.approximate)
            #expect(a?.price == fresh?.price)   // deterministic across instances
        }
    }
}
