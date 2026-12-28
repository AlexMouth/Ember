import Foundation
import Testing

@testable import Ember

@Suite struct RefreshPartsTests {
    private func entry(_ key: String, ts: Double = 1_780_000_000, input: Int = 1000, session: String? = nil, dir: String = "/w/site") -> Entry {
        Entry(key: key, ts: ts, model: "claude-sonnet-4-5", project: "site", input: input, output: 10, cacheRead: 0, cacheWrite: 0,
              session: session, dir: dir)
    }

    @Test func onlyTheAIThatChangedIsComputedAgain() {
        let parts = ProviderParts()
        let claude = [entry("a", session: "s"), entry("b", ts: 1_780_003_600, session: "s")]
        let codex = [entry("c", dir: "/w/other")]
        let first = parts.update([(ClaudeCode(), ScanOutput(entries: claude)), (Codex(), ScanOutput(entries: codex))])
        #expect(parts.computed == 2)

        // Same entries in another order: nothing to compute.
        _ = parts.update([(ClaudeCode(), ScanOutput(entries: claude.reversed())), (Codex(), ScanOutput(entries: codex))])
        #expect(parts.computed == 0)

        // Codex wrote something: only Codex is computed again.
        let more = codex + [entry("d", dir: "/w/other")]
        let second = parts.update([(ClaudeCode(), ScanOutput(entries: claude)), (Codex(), ScanOutput(entries: more))])
        #expect(parts.computed == 1)

        // An entry changed in place (same key, more tokens) counts as a change too.
        var changed = claude
        changed[0].input += 1
        _ = parts.update([(ClaudeCode(), ScanOutput(entries: changed)), (Codex(), ScanOutput(entries: more))])
        #expect(parts.computed == 1)

        // The totals put together are those of a full computation.
        let full = Store.aggregate([(ClaudeCode(), ScanOutput(entries: claude)), (Codex(), ScanOutput(entries: more))])
        let combined = Store.combine(second)
        #expect(combined.0 == full.0 && combined.1 == full.1)
        #expect(Store.combine(first).0 != full.0)
        #expect(second[0].costs.count == 2 && second[1].costs.isEmpty)

        // After new prices or an erasure, everything is computed again.
        parts.clear()
        _ = parts.update([(ClaudeCode(), ScanOutput(entries: claude)), (Codex(), ScanOutput(entries: more))])
        #expect(parts.computed == 2)
    }

    @Test func sessionsAreKeptUntilTheirEntriesOrNamesChange() {
        let parts = ProviderParts()
        let es = [entry("a", session: "s1"), entry("b", ts: 1_780_000_060, session: "s1")]
        let names = ProjectNames(["/w/site"])
        let one = parts.sessions("claude", entries: es, names: names, keys: ["/w/site"])
        #expect(one.count == 1 && one[0].messages == 2)
        #expect(parts.sessions("claude", entries: es, names: names, keys: ["/w/site"]) == one)
        let more = parts.sessions("claude", entries: es + [entry("c", ts: 1_780_000_120, session: "s1")], names: names, keys: ["/w/site"])
        #expect(more[0].messages == 3)
    }

    /// Only the conversation that moved is computed again, and the list is that of a full computation.
    @Test func onlyTheConversationThatMovedIsComputedAgain() {
        let parts = ProviderParts(), names = ProjectNames(["/w/site"]), keys: Set = ["/w/site"]
        var es = (0..<5).flatMap { s in (0..<4).map { entry("\(s)-\($0)", ts: 1_780_000_000 + Double(s * 100 + $0), session: "s\(s)") } }
        var notes = ["s1": SessionNote(title: "Un")]
        func check(_ computed: Int) {
            let list = parts.sessions("claude", entries: es, names: names, keys: keys, notes: notes)
            #expect(parts.computedSessions == computed)
            #expect(list == ProviderParts().sessions("claude", entries: es, names: names, keys: keys, notes: notes))
        }
        check(5)
        es[9].output += 7  // a message still being written
        check(1)
        es.append(entry("new", ts: 1_780_009_000, session: "s0"))
        check(1)
        es.shuffle()
        check(0)
        notes["s3"] = SessionNote(title: "Trois")
        check(1)
        es.removeAll { $0.session == "s2" }
        check(0)
        _ = parts.sessions("claude", entries: es, names: names, keys: ["/w/site", "/w/autre"], notes: notes)
        #expect(parts.computedSessions == 4)  // a name can depend on the other projects
    }

    @Test func lastScanIsSavedAtMostEveryTenMinutesAndErased() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = LastScanDisk(url: dir.appendingPathComponent("last-scan.json"))
        #expect(disk.load() == nil)
        let rec = UsageRecord(entry("a"), provider: "claude")
        let session = SessionInfo(id: "s", projectKey: "/w/site", project: "site", model: "m", start: Date(timeIntervalSince1970: 1),
                                  last: Date(timeIntervalSince1970: 2), messages: 1, tokens: 3, cost: 0.5, active: 1)
        let scan = LastScan(records: [rec], hours: [HourBucket(provider: "claude", hour: 5, tokens: 3, cost: 0.5)],
                            sessions: [session], costs: [(ts: 1, cost: 0.5)])
        disk.offer(scan)
        disk.save(every: 600)
        #expect(disk.load() == scan && disk.load()?.claudeCosts.first?.cost == 0.5)

        // A newer scan waits for the ten minutes, or for the quit.
        var newer = scan
        newer.records = []
        disk.offer(newer)
        disk.save(every: 600)
        #expect(disk.load() == scan)
        disk.save()
        #expect(disk.load() == newer)

        // A file from another format is ignored.
        try Data(#"{"format":99,"records":[],"hours":[],"sessions":[],"costs":[]}"#.utf8).write(to: disk.url)
        #expect(disk.load() == nil)

        disk.offer(scan)
        #expect(disk.reset(remove: FileManager.default.removeItem(at:)))
        disk.save()
        #expect(!FileManager.default.fileExists(atPath: disk.url.path))
    }
}
