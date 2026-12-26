import Foundation
import Testing

@testable import Ember

@Suite struct LogSizeTests {
    func write(_ url: URL, _ bytes: Int) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: url)
    }

    @Test func aFolderCountsEverythingItContains() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir.appendingPathComponent("a.jsonl"), 100_000)
        try write(dir.appendingPathComponent("p/.hidden/b.jsonl"), 200_000)
        let size = try #require(LogSize.bytes(at: dir.path))
        #expect(size >= 300_000 && size < 340_000)  // whole disk blocks
        #expect(LogSize.bytes(at: dir.path + "/missing") == nil)
    }

    @Test func aDatabaseCountsWithItsSideFiles() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = dir.appendingPathComponent("d.sqlite3")
        try write(db, 50_000)
        try write(URL(fileURLWithPath: db.path + "-wal"), 100_000)
        try write(dir.appendingPathComponent("other"), 900_000)
        let size = try #require(LogSize.bytes(at: db.path))
        #expect(size >= 150_000 && size < 200_000)
    }

    @Test func theHeaviestPlaceIsTheOneOpened() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let small = dir.appendingPathComponent("small"), big = dir.appendingPathComponent("big"), link = dir.appendingPathComponent("link")
        try write(small.appendingPathComponent("a"), 10_000)
        try write(big.appendingPathComponent("a"), 90_000)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: big)
        let found = LogSize.measure(["x": [small.path, big.path, link.path], "none": [dir.path + "/missing"]])
        #expect(Set(found.keys) == ["x"])
        let x = try #require(found["x"])
        #expect(x.path.hasSuffix("/big"))
        #expect(x.bytes >= 100_000 && x.bytes < 130_000)  // the link to the same folder is not counted again
    }

    @Test func everyAIWithReadableLogsIsMeasured() {
        #expect(Set(LogSize.places.keys) == ["claude", "codex", "gemini", "mistral", "kiro", "cursor"])
    }
}
