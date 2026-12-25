import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

// MARK: - FileCache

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

// MARK: - SQLite

@Suite struct SQLiteTests {
    private func sql(_ db: URL, _ text: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        p.arguments = [db.path, text]
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }

    @Test func noDataIsNotAFailedRead() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("d.sqlite"), c = FileCache(url: dir.appendingPathComponent("c.json"))
        let absent = c.readDatabase(db.path) { Codex.totals(db.path) }
        #expect(absent.entries.isEmpty && absent.ok)
        #expect(!FileManager.default.fileExists(atPath: db.path))
        try sql(db, "create table other(x)")
        #expect(Codex.totals(db.path)?.isEmpty == true)
        #expect(KiroCLI.conversations(db.path)?.isEmpty == true)
        #expect(CursorIDE.conversations(db.path)?.isEmpty == true)
    }

    @Test func failedReadsAreReported() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = dir.appendingPathComponent("text"), old = dir.appendingPathComponent("old")
        try String(repeating: "not a database ", count: 100).write(to: text, atomically: true, encoding: .utf8)
        #expect(Codex.totals(text.path) == nil)
        try sql(old, "create table threads(id)")
        #expect(Codex.totals(old.path) == nil)   // a column is missing
        // Fails on its second row.
        var rows = 0
        try sql(old, "create table t(v); insert into t values('{}'), ('broken')")
        #expect(!SQL.read(old.path, table: "t", [("select json_extract(v, '$.a') from t", { _ in rows += 1 })]))
        #expect(rows == 1)
    }

    @Test func aLockedDatabaseKeepsWhatWasRead() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("d.sqlite"), c = FileCache(url: dir.appendingPathComponent("c.json"))
        try sql(db, "create table threads(id, model, cwd, tokens_used, updated_at); insert into threads values('a', '', '/w/app', 100, 5)")
        var reads = 0
        func read() -> (entries: [Entry], ok: Bool) { c.readDatabase(db.path) { reads += 1; return Codex.totals(db.path) } }
        let first = read()
        #expect(first.ok && first.entries.map(\.key) == ["codex|a"])
        #expect(first.entries.first?.input == 85 && first.entries.first?.estimated == true && first.entries.first?.dir == "/w/app")
        #expect(read().ok && reads == 1)   // unchanged

        try sql(db, "insert into threads values('b', 'm', '', 100, 5)")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        #expect(sqlite3_open(db.path, &handle) == SQLITE_OK)
        #expect(sqlite3_exec(handle, "begin exclusive", nil, nil, nil) == SQLITE_OK)
        let locked = read()
        #expect(!locked.ok && locked.entries.map(\.key) == ["codex|a"])
        #expect(sqlite3_exec(handle, "rollback", nil, nil, nil) == SQLITE_OK)
        let after = read()
        #expect(after.ok && after.entries.map(\.key).sorted() == ["codex|a", "codex|b"])
    }

    @Test func changesStillInTheWriteAheadLogAreRead() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("d.sqlite"), c = FileCache(url: dir.appendingPathComponent("c.json"))
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        #expect(sqlite3_open(db.path, &handle) == SQLITE_OK)
        func run(_ s: String) { #expect(sqlite3_exec(handle, s, nil, nil, nil) == SQLITE_OK) }
        run("pragma journal_mode = wal")
        run("create table threads(id, model, cwd, tokens_used, updated_at)")
        run("insert into threads values('a', 'm', '', 100, 5)")
        #expect(c.readDatabase(db.path) { Codex.totals(db.path) }.entries.count == 1)
        run("insert into threads values('b', 'm', '', 100, 5)")
        let after = c.readDatabase(db.path) { Codex.totals(db.path) }
        #expect(after.ok && after.entries.count == 2)
    }

    @Test func cursorSkipsValuesThatAreNotJSON() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("state.vscdb"), id = UUID().uuidString
        try sql(db, """
        create table cursorDiskKV(key, value);
        insert into cursorDiskKV values
          ('composerData:\(id)', '{"composerId":"\(id)","contextTokensUsed":500,"createdAt":1000,"modelConfig":{"modelName":"m"}}'),
          ('composerData:broken', 'oops'), ('composerData:null', null), ('composerData:blob', x'00ff00'),
          ('bubbleId:\(id):1', '{"type":2,"text":"12345678"}'), ('bubbleId:\(id):2', 'oops'),
          ('bubbleId:\(id):3', cast('{"type":2,"text":"1234"}' as blob)), ('bubbleId:\(id):4', x'00ff00')
        """)
        let es = try #require(CursorIDE.conversations(db.path))
        #expect(es.map(\.key) == ["cursor|" + id])
        #expect(es.first?.input == 500 && es.first?.output == 3 && es.first?.model == "m" && es.first?.ts == 1)
    }
}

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
