import Foundation
import Testing

@testable import Ember

@Suite struct FileWatcherTests {
    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func add() { lock.lock(); n += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }

    @Test func noticesANewLog() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("a/b"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let count = Count()
        let watcher = FileWatcher(folders: [dir.resolvingSymlinksInPath().path], latency: 0.1) { count.add() }
        #expect(watcher != nil)
        try await Task.sleep(for: .milliseconds(300))
        // Written by another process, as an AI would: the watcher ignores what Ember writes itself.
        let touch = try Process.run(URL(fileURLWithPath: "/usr/bin/touch"), arguments: [dir.appendingPathComponent("a/b/log.jsonl").path])
        touch.waitUntilExit()
        for _ in 0..<50 where count.value == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(count.value > 0)
        withExtendedLifetime(watcher) {}
    }

    @Test func missingFoldersAreLeftOut() {
        #expect(FileWatcher(folders: ["/no/such/folder-\(UUID().uuidString)"]) { } == nil)
    }
}
