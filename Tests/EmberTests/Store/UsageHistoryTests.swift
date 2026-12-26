import Foundation
import Testing

@testable import Ember

@Suite struct UsageHistoryTests {
    private func entry(_ k: String, out: Int = 1, estimated: Bool = false) -> Entry {
        Entry(key: k, ts: 0, model: "m", project: "p", input: 1, output: out, cacheRead: 0, cacheWrite: 0, estimated: estimated)
    }

    /// A cache in its own folder, next to a folder of logs.
    private struct Fixture {
        let dir: URL
        var url: URL { dir.appendingPathComponent("cache.json") }
        var history: URL { dir.appendingPathComponent("usage-history.json") }
        var logs: URL { dir.appendingPathComponent("logs") }
        init() throws {
            dir = try tempDir()
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        }
        func open() -> FileCache { FileCache(url: url) }
        /// Reads a log, then deletes it without pruning.
        func readAndDelete(_ c: FileCache, _ name: String, _ es: [Entry]) throws {
            let f = logs.appendingPathComponent(name)
            try name.write(to: f, atomically: true, encoding: .utf8)
            _ = c.read( f.path) { es }
            try FileManager.default.removeItem(at: f)
        }
        func prune(_ c: FileCache) { c.prune(keeping: [], prefix: logs.path, provider: "p") }
        func clean() { try? FileManager.default.removeItem(at: dir) }
    }

    private func outputs(_ c: FileCache, _ live: [Entry] = [], provider: String = "p") -> [String: Int] {
        Dictionary(uniqueKeysWithValues: c.includingHistory(live, provider: provider).map { ($0.key, $0.output) })
    }

    @Test func deletedLogsSurviveARestart() throws {
        let x = try Fixture()
        defer { x.clean() }
        let c = x.open()
        try x.readAndDelete(c, "a", [entry("a"), entry("quota|a")])
        c.save()
        #expect(!FileManager.default.fileExists(atPath: x.history.path))
        // The log disappears while Ember is closed: the cache still holds it.
        let d = x.open()
        x.prune(d)
        #expect(outputs(d) == ["a": 1])   // quota pseudo-entries are not usage
        d.save()
        #expect(!d.isDirty)
        let e = x.open()
        #expect(e.count == 0 && outputs(e) == ["a": 1])
        #expect(outputs(e, provider: "other").isEmpty)
        x.prune(e)
        #expect(!e.isDirty)
    }

    @Test func eachUsageCountsOnce() throws {
        let x = try Fixture()
        defer { x.clean() }
        let c = x.open()
        try x.readAndDelete(c, "a", [entry("k", out: 9), entry("e", out: 5), entry("est", out: 7, estimated: true)])
        try x.readAndDelete(c, "copy", [entry("k", out: 3), entry("e", out: 50, estimated: true)])
        x.prune(c)
        #expect(outputs(c) == ["k": 9, "e": 5, "est": 7])
        // The log came back: what it says now wins, and nothing is added twice.
        #expect(outputs(c, [entry("k", out: 2)]) == ["k": 2, "e": 5, "est": 7])
        // Same log present twice, as with a Codex .jsonl and its .zst.
        #expect(outputs(c, [entry("n", out: 1), entry("n", out: 4)])["n"] == 4)
        // A database total gives way to the exact usage, not to another estimate.
        #expect(outputs(c, [entry("e", out: 80, estimated: true), entry("est", out: 8, estimated: true)])
            == ["k": 9, "e": 5, "est": 8])
    }

    @Test func failedReadsKeepWhatWasRead() throws {
        let x = try Fixture()
        defer { x.clean() }
        let c = x.open(), f = x.logs.appendingPathComponent("a")
        try "1".write(to: f, atomically: true, encoding: .utf8)
        _ = c.read( f.path) { [entry("a")] }
        try "22".write(to: f, atomically: true, encoding: .utf8)
        var got = c.read(f.path) { nil }
        #expect(got.entries.map(\.key) == ["a"] && !got.ok)
        got = c.read(f.path) { [entry("b")] }
        #expect(got.entries.map(\.key) == ["b"] && got.ok)   // tried again

        // Never read: empty, not recorded, and tried again although it did not change.
        let g = x.logs.appendingPathComponent("g")
        try "1".write(to: g, atomically: true, encoding: .utf8)
        got = c.read(g.path) { nil }
        #expect(got.entries.isEmpty && !got.ok && c.count == 1)
        c.save()
        #expect(x.open().count == 1)
        got = c.read(g.path) { [entry("g")] }
        #expect(got.entries.map(\.key) == ["g"] && got.ok && c.count == 2)
        // Deleted between the listing and the read: not a failure.
        got = c.read(x.logs.path + "/gone") { nil }
        #expect(got.entries.isEmpty && got.ok && c.count == 2)

        // Append-only log deleted between the listing and the read.
        let s = x.logs.appendingPathComponent("s")
        try "1\n".write(to: s, atomically: true, encoding: .utf8)
        func scan() -> [String] { c.appendedEntries(for: s.path, parse: { _ in [entry("s")] }, merge: { $0 + $1 }).map(\.key) }
        #expect(scan() == ["s"])
        try FileManager.default.removeItem(at: s)
        #expect(scan() == ["s"])
        x.prune(c)
        #expect(outputs(c)["s"] == 1)
    }

    @Test func failedHistoryWriteLeavesTheCacheAlone() throws {
        let x = try Fixture()
        defer { x.clean() }
        let c = x.open()
        try x.readAndDelete(c, "a", [entry("a")])
        c.save()
        // A folder in place of the history can be neither read nor replaced.
        try FileManager.default.createDirectory(at: x.history, withIntermediateDirectories: true)
        x.prune(c)
        c.save()
        #expect(c.isDirty && c.historyUnsaved)
        #expect(x.open().count == 1)   // the deleted log is still in the cache file
        try FileManager.default.removeItem(at: x.history)
        c.save()
        #expect(!c.isDirty && !c.historyUnsaved)
        let d = x.open()
        #expect(d.count == 0 && outputs(d) == ["a": 1])
    }

    @Test func corruptHistoryIsSetAside() throws {
        let x = try Fixture()
        defer { x.clean() }
        try "not json".write(to: x.history, atomically: true, encoding: .utf8)
        let c = x.open()
        c.save()
        #expect(try String(contentsOf: x.history, encoding: .utf8) == "not json")   // untouched until needed
        try x.readAndDelete(c, "a", [entry("a")])
        x.prune(c)
        c.save()
        #expect(outputs(x.open()) == ["a": 1])
        let aside = try #require(c.files.dropFirst(2).first)
        #expect(try String(contentsOf: aside, encoding: .utf8) == "not json")
    }

    @Test func writesFromAnotherInstanceAreMerged() throws {
        let x = try Fixture()
        defer { x.clean() }
        let a = x.open(), b = x.open()
        try x.readAndDelete(a, "a", [entry("a")])
        try x.readAndDelete(b, "b", [entry("b")])
        x.prune(a); x.prune(b)
        a.save(); b.save()
        #expect(outputs(b) == ["a": 1, "b": 1])
        #expect(outputs(x.open()) == ["a": 1, "b": 1])
    }

    @Test func resetErasesDiskAndMemory() throws {
        let x = try Fixture()
        defer { x.clean() }
        let c = x.open()
        try x.readAndDelete(c, "a", [entry("a")])
        x.prune(c)
        try x.readAndDelete(c, "b", [entry("b")])
        c.save()
        try "old".write(to: x.dir.appendingPathComponent("usage-history-illisible-1.json"), atomically: true, encoding: .utf8)
        #expect(c.files.count == 3)

        // What cannot be removed is kept.
        struct Refused: Error {}
        #expect(!c.reset { if $0.lastPathComponent == "usage-history.json" { throw Refused() }; try FileManager.default.removeItem(at: $0) })
        #expect(c.count == 0 && outputs(c) == ["a": 1])

        #expect(c.reset { try FileManager.default.removeItem(at: $0) })
        #expect(outputs(c).isEmpty && !c.isDirty)
        c.save()
        #expect(c.files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func onlyLogBasedSourcesKeepAHistory() {
        #expect(Set(Discovery.providers().filter(\.keepsHistory).map(\.id)) == ["claude", "codex", "gemini", "mistral"])
    }
}
