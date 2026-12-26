import Foundation
import SQLite3
import Testing

@testable import Ember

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
