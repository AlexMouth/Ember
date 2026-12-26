import Foundation
import Testing

@testable import Ember

@Suite struct FileCacheTests {
    private func entry(_ k: String) -> Entry {
        Entry(key: k, ts: 0, model: "m", project: "p", input: 1, output: 1, cacheRead: 0, cacheWrite: 0)
    }

    @Test func hitsMissesPruneAndSave() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let data = dir.appendingPathComponent("logs"), cacheURL = dir.appendingPathComponent("cache.json")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let a = data.appendingPathComponent("a.jsonl").path, b = data.appendingPathComponent("b.jsonl").path
        try "x".write(toFile: a, atomically: true, encoding: .utf8)
        try "y".write(toFile: b, atomically: true, encoding: .utf8)

        let c = FileCache(url: cacheURL)
        #expect(!c.isDirty)
        var parses = 0
        _ = c.read( a) { parses += 1; return [entry("a")] }
        _ = c.read( b) { parses += 1; return [entry("b")] }
        _ = c.read( a) { parses += 1; return [] }
        #expect(parses == 2)            // second read of `a` is a hit
        #expect(c.isDirty)
        c.save()
        #expect(!c.isDirty)
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))

        // Nothing changed: save must not rewrite the file.
        try FileManager.default.removeItem(at: cacheURL)
        c.save()
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))

        // Reload from disk, then prune a file that disappeared.
        c.prune(keeping: [a, b], prefix: data.path, provider: "p")
        #expect(!c.isDirty)
        c.prune(keeping: [a], prefix: data.path + "/", provider: "p")
        #expect(c.isDirty && c.count == 1)
        c.save()
        let reloaded = FileCache(url: cacheURL)
        #expect(reloaded.count == 1)
        var reparsed = false
        #expect(reloaded.read(a) { reparsed = true; return [] }.entries.first?.key == "a")
        #expect(!reparsed)

        // A modified file is parsed again.
        try "changed!".write(toFile: a, atomically: true, encoding: .utf8)
        #expect(reloaded.read(a) { [entry("a2")] }.entries.first?.key == "a2")
    }

    @Test func cacheWritesWaitButNothingIsLost() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cacheURL = dir.appendingPathComponent("cache.json")
        let a = dir.appendingPathComponent("a.jsonl").path, b = dir.appendingPathComponent("b.jsonl").path
        try "x".write(toFile: a, atomically: true, encoding: .utf8)
        try "y".write(toFile: b, atomically: true, encoding: .utf8)

        let c = FileCache(url: cacheURL)
        _ = c.read(a) { [entry("a")] }
        c.save(cacheEvery: 600)  // never written yet: written now
        #expect(FileCache(url: cacheURL).count == 1)

        _ = c.read(b) { [entry("b")] }
        c.save(cacheEvery: 600)  // too soon: the file waits
        #expect(!c.isDirty)      // but the change was seen, so no new computation follows
        #expect(FileCache(url: cacheURL).count == 1)

        c.save()                 // on quit: the waiting change is written
        #expect(FileCache(url: cacheURL).count == 2)
    }

    @Test func appendedLogsParseOnlyNewBytes() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        func line(_ id: String, _ out: Int) -> String {
            #"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","requestId":"r\#(id)","message":{"id":"\#(id)","model":"claude-sonnet-4-5","usage":{"input_tokens":1,"output_tokens":\#(out)}}}"#
        }
        let f = dir.appendingPathComponent("s.jsonl")
        let c = FileCache(url: dir.appendingPathComponent("c.json"))
        var parsedBytes = 0
        func scan() -> [String: Int] {
            let es = c.appendedEntries(for: f.path, parse: { parsedBytes += $0.count; return ClaudeCode.parse(data: $0) },
                                       merge: ClaudeCode.merge)
            return Dictionary(uniqueKeysWithValues: es.map { ($0.key, $0.output) })
        }
        func append(_ s: String) throws {
            let h = try FileHandle(forWritingTo: f)
            try h.seekToEnd(); try h.write(contentsOf: Data(s.utf8)); try h.close()
        }

        try (line("a", 3) + "\n").write(to: f, atomically: false, encoding: .utf8)
        #expect(scan() == ["a|ra": 3])
        let firstSize = parsedBytes

        // A trailing line without newline is counted, then read again once it is complete.
        try append(line("b", 5))
        parsedBytes = 0
        #expect(scan() == ["a|ra": 3, "b|rb": 5])
        #expect(parsedBytes == line("b", 5).utf8.count)   // only the new bytes
        try append("\n" + line("a", 40) + "\n")
        parsedBytes = 0
        #expect(scan() == ["a|ra": 40, "b|rb": 5])
        #expect(parsedBytes < firstSize * 3)

        // Unchanged file: nothing parsed at all.
        parsedBytes = 0
        _ = scan()
        #expect(parsedBytes == 0)

        // Survives a reload of the cache from disk.
        c.save()
        let reloaded = FileCache(url: dir.appendingPathComponent("c.json"))
        try append(line("c", 1) + "\n")
        parsedBytes = 0
        let es = reloaded.appendedEntries(for: f.path, parse: { parsedBytes += $0.count; return ClaudeCode.parse(data: $0) },
                                          merge: ClaudeCode.merge)
        #expect(Set(es.map(\.key)) == ["a|ra", "b|rb", "c|rc"])
        #expect(parsedBytes == line("c", 1).utf8.count + 1)
    }

    @Test func rewrittenLogIsParsedInFull() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        func line(_ id: String) -> String {
            #"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","requestId":"r","message":{"id":"\#(id)","model":"claude-sonnet-4-5","usage":{"output_tokens":1}}}"# + "\n"
        }
        let f = dir.appendingPathComponent("s.jsonl")
        let c = FileCache(url: dir.appendingPathComponent("c.json"))
        func scan() -> Set<String> {
            Set(c.appendedEntries(for: f.path, parse: { ClaudeCode.parse(data: $0) }, merge: ClaudeCode.merge).map(\.key))
        }
        try line("a").write(to: f, atomically: false, encoding: .utf8)
        #expect(scan() == ["a|r"])
        // Same path, different content and longer: the old entry must not survive.
        try (line("x") + line("y")).write(to: f, atomically: false, encoding: .utf8)
        #expect(scan() == ["x|r", "y|r"])
        // Truncated.
        try line("z").write(to: f, atomically: false, encoding: .utf8)
        #expect(scan() == ["z|r"])
    }

    @Test func pruneIgnoresSiblingPrefixes() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let c = FileCache(url: dir.appendingPathComponent("c.json"))
        let other = dir.appendingPathComponent("logs-other/x.jsonl").path
        _ = c.read( other) { [entry("o")] }
        c.save()
        c.prune(keeping: [], prefix: dir.appendingPathComponent("logs").path, provider: "p")
        #expect(c.count == 1 && !c.isDirty)   // "/logs" must not match "/logs-other"
    }

    @Test(arguments: [nil, 3]) func claudeLogsCachedInAnOlderFormatAreParsedAgain(format: Int?) throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("s.jsonl"), url = dir.appendingPathComponent("c.json")
        try "x\n".write(to: f, atomically: false, encoding: .utf8)
        let old = ["\(f.path)": FileCache.CachedFile(sig: FileCache.signature(f.path), entries: [entry("old")], format: format)]
        try JSONEncoder().encode(old).write(to: url)
        var parses = 0
        func scan(_ c: FileCache) -> [String] {
            c.appendedEntries(for: f.path, parse: { _ in parses += 1; return [entry("new")] }, merge: { $0 + $1 }).map(\.key)
        }
        let c = FileCache(url: url)
        #expect(scan(c) == ["new"] && parses == 1)
        c.save()
        #expect(scan(FileCache(url: url)) == ["new"] && parses == 1)
    }
}
