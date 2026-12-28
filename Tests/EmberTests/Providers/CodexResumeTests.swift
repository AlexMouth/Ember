import Foundation
import Testing

@testable import Ember

/// A rollout read bit by bit must give what it gives read in one go.
@Suite struct CodexResumeTests {
    private let name = "rollout-2026-05-01T10-00-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl"

    private func tokens(_ minute: Int, _ input: Int, last: Int, used: Int? = nil) -> String {
        let limits = used.map { #","rate_limits":{"primary":{"used_percent":\#($0),"window_minutes":300,"resets_at":1777640400}}"# } ?? ""
        return #"{"timestamp":"2026-05-01T10:\#(String(format: "%02d", minute)):00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"cached_input_tokens":\#(input / 2),"output_tokens":\#(minute)},"last_token_usage":{"input_tokens":\#(last),"cached_input_tokens":\#(last / 2),"output_tokens":1}}\#(limits)}}"#
    }

    private var log: [String] {
        [tokens(1, 10, last: 10),  // before the folder and the first model are known
         #"{"type":"session_meta","payload":{"cwd":"/w/child"}}"#,
         #"{"type":"session_meta","payload":{"cwd":"/w/parent"}}"#,
         #"{"type":"turn_context","payload":{"model":"model-a"}}"#,
         tokens(2, 30, last: 20, used: 5),
         #"{"type":"response_item","payload":{"text":"é, nothing to count"}}"#,
         #"{"type":"event_msg","payload":{"type":"thread_settings_applied","thread_settings":{"service_tier":"priority"}}}"#,
         tokens(3, 60, last: 30),
         tokens(3, 60, last: 30),  // repeated
         #"{"type":"turn_context","payload":{"model":"model-b"}}"#,
         tokens(4, 8, last: 8, used: 9)]  // starts over
            // Enough usage at the same time for the order of the keys ("|10" before "|2") to matter.
            + (1...12).map { tokens(5, 8 + $0 * 10, last: 10) }
    }

    @Test(arguments: [1, 7, 150, 400]) func anyCutGivesTheSameUsage(step: Int) throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent(name), cacheURL = dir.appendingPathComponent("c.json")
        let text = Data((log.joined(separator: "\n") + "\n").utf8)
        let whole = Codex.parse(lines: log.map { Substring($0) }, path: f.path)
        #expect(whole.count == 17)  // 16 uses and the quota

        try Data().write(to: f)
        var cache = FileCache(url: cacheURL)
        var at = 0, reads = 0
        while at < text.count {
            let end = min(text.count, at + step * (step == 1 ? 37 : 1))
            let h = try FileHandle(forWritingTo: f)
            try h.seekToEnd(); try h.write(contentsOf: text[at..<end]); try h.close()
            at = end
            let read = Codex.entries(of: f.path, cache: cache)
            #expect(read.ok)
            // Each reading equals a full one of the same bytes.
            let soFar = text[..<at].split(separator: 0x0A).map { Substring(String(decoding: $0, as: UTF8.self)) }
            #expect(read.entries == Codex.parse(lines: soFar, path: f.path))
            reads += 1
            if reads % 3 == 0 {  // quit and open again
                cache.save()
                cache = FileCache(url: cacheURL)
            }
        }
        #expect(Codex.entries(of: f.path, cache: cache).entries == whole)
    }

    @Test func onlyTheAddedLinesAreRead() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent(name)
        let c = FileCache(url: dir.appendingPathComponent("c.json"))
        var sizes: [Int] = []
        func scan() -> [Entry] {
            c.resumedEntries(for: f.path) {
                sizes.append($0.count + $1.count)
                return Codex.resume(lines: $0, unfinished: $1, before: $2, path: f.path)
            }.entries
        }
        try Data((log.joined(separator: "\n") + "\n").utf8).write(to: f)
        _ = scan()
        let added = tokens(6, 500, last: 372) + "\n"
        let h = try FileHandle(forWritingTo: f)
        try h.seekToEnd(); try h.write(contentsOf: Data(added.utf8)); try h.close()
        #expect(scan().count == 18)
        #expect(sizes.last == added.utf8.count)
        // Rewritten under the same name: read from its start.
        try Data((log[0] + "\n").utf8).write(to: f)
        #expect(scan() == Codex.parse(lines: [Substring(log[0])], path: f.path))
    }
}
