import Foundation
import Testing

@testable import Ember

@Suite struct MistralTests {
    private func request(_ id: String, at ms: Int, input: Int, cached: Int, output: Int) -> String {
        #"{"type":"core_input","payload":{"input":{"command":{"action_id":"\#(id)","type":"completion_succeeded","result":{"usage":{"cache_write_tokens":0,"cached_input_tokens":\#(cached),"input_tokens":\#(input),"output_tokens":\#(output),"reasoning_tokens":5}}},"determinism":{"time_unix_ms":\#(ms)}},"result":{"result":{"usage":{"input_tokens":\#(input)}}}}}"# + "\n"
    }

    private func meta(input: Int, cached: Int, output: Int) -> String {
        #"{"session_id":"s1","start_time":"2026-12-17T18:37:12.845000+00:00","end_time":null,"title":"Un titre","title_source":"auto","environment":{"working_directory":"/w/app"},"config":{"active_model":"mistral-5-0-nano","model_name":"mistral-5-0-nano"},"token_usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cached_input_tokens":\#(cached)}}"#
    }

    @Test func journalAndTotalNeverCountTwice() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = dir.appendingPathComponent("logs/unified/s1"), journal = session.appendingPathComponent("journal")
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: true)
        let metaURL = session.appendingPathComponent("meta.json"), log = journal.appendingPathComponent("0001.jsonl")
        try meta(input: 1000, cached: 800, output: 100).write(to: metaURL, atomically: true, encoding: .utf8)
        try (request("a", at: 1_797_619_267_404, input: 300, cached: 250, output: 40) + #"{"type":"delta"}"# + "\n")
            .write(to: log, atomically: true, encoding: .utf8)
        let cache = FileCache(url: dir.appendingPathComponent("cache.json"))
        let root = dir.appendingPathComponent("logs").path

        func check(_ out: ScanOutput, input: Int, cached: Int, output: Int, count: Int) {
            #expect(out.entries.reduce(0) { $0 + $1.input } == input - cached)
            #expect(out.entries.reduce(0) { $0 + $1.cacheRead } == cached)
            #expect(out.entries.reduce(0) { $0 + $1.output } == output)
            #expect(out.entries.count == count)
        }
        let first = MistralVibe().scan(cache: cache, root: root)
        check(first, input: 1000, cached: 800, output: 100, count: 2)
        #expect(first.notes["s1"]?.title == "Un titre")
        #expect(first.entries.allSatisfy { $0.session == "s1" && $0.project == "app" && $0.dir == "/w/app" && $0.model == "mistral-5-0-nano" })
        #expect(first.entries.contains { $0.prompt == 300 && $0.ts == 1_797_619_267.404 })
        #expect(first.entries.contains { $0.prompt == nil && $0.input == 150 && $0.output == 60 })

        // Vibe replaces the journal: what was read before stays, the total still holds.
        try FileManager.default.removeItem(at: log)
        try request("b", at: 1_797_700_000_000, input: 500, cached: 400, output: 10)
            .write(to: journal.appendingPathComponent("0002.jsonl"), atomically: true, encoding: .utf8)
        try meta(input: 1500, cached: 1200, output: 110).write(to: metaURL, atomically: true, encoding: .utf8)
        check(MistralVibe().scan(cache: cache, root: root), input: 1500, cached: 1200, output: 110, count: 3)

        // The whole conversation is deleted: its usage is kept.
        try FileManager.default.removeItem(at: session)
        check(MistralVibe().scan(cache: cache, root: root), input: 1500, cached: 1200, output: 110, count: 3)
    }

    @Test func olderVersionsKeepTheTotalInStats() throws {
        let json = #"{"session_id":"old","start_time":"2026-01-01T12:00:00Z","stats":{"session_prompt_tokens":10,"session_completion_tokens":20},"config":{"active_model":"devstral-2512"}}"#
        let e = try #require(MistralVibe.parse(meta: Data(json.utf8), path: "/x/session_1/meta.json")?.first)
        #expect(e.input == 10 && e.output == 20 && e.cacheRead == 0 && e.model == "devstral-2512" && e.project == "Vibe")
        #expect(MistralVibe.parse(meta: Data(json.utf8.dropLast(9)), path: "/x/meta.json") == nil)
        #expect(MistralVibe.parse(meta: Data("{}".utf8), path: "/x/meta.json") == [])
    }

    @Test func pricesAndNames() throws {
        for id in ["mistral-5-0-nano", "mistral-5-nano"] {
            let p = try #require(Pricing.shared.lookup(id))
            #expect(!p.approximate && p.key == "mistral/mistral-5-nano" && p.price.input == 0.105)
            #expect(modelName(id) == "Mistral 5 Nano")
        }
        #expect(Pricing.shared.lookup("mistral-9-flash") == nil, "never a Gemini price")
        #expect(modelName("devstral-small-2507") == "Devstral Small 2507")
        #expect(modelName("mistral-medium-3-5") == "Mistral Medium 3.5")
    }
}
