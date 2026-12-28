import Foundation
import Testing

@testable import Ember

@Suite struct FileListingTests {
    /// The direct reading must give what `FileManager` gave: same files, same order.
    @Test func sameFilesInTheSameOrderAsTheSystem() throws {
        let fm = FileManager.default, dir = try tempDir(), out = try tempDir()
        defer { for d in [dir, out] { try? fm.removeItem(at: d) } }
        for d in ["b/deep/er", "a", ".hidden", "é accent", "folder.jsonl"] {
            try fm.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true)
        }
        try "x".write(to: out.appendingPathComponent("outside.jsonl"), atomically: true, encoding: .utf8)
        for f in ["z.jsonl", "a/1.jsonl", "a/2.json", "b/deep/er/3.jsonl", "b/4.jsonl.zst", ".hidden/5.jsonl", "é accent/é.jsonl",
                  "folder.jsonl/6.jsonl", ".7.jsonl", "a/note.txt"] {
            try "x".write(to: dir.appendingPathComponent(f), atomically: true, encoding: .utf8)
        }
        try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: out)
        try fm.createSymbolicLink(at: dir.appendingPathComponent("b/file-link.jsonl"), withDestinationURL: out.appendingPathComponent("outside.jsonl"))

        func system(_ ext: String) -> [String] {
            (fm.enumerator(atPath: dir.path)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(ext) }.map { dir.path + "/" + $0 }
        }
        #expect(system(".jsonl").count == 9)
        #expect(files(under: dir.path, ext: ".jsonl") == system(".jsonl"))
        #expect(files(under: dir.path, exts: [".jsonl.zst", ".json", ".jsonl"]) == [system(".jsonl.zst"), system(".json"), system(".jsonl")])
        #expect(files(under: dir.path + "/missing", ext: ".jsonl").isEmpty)
    }
}
