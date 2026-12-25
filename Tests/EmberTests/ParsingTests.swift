import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

@Suite struct ParsingTests {
    @Test func quickDatesMatchTheSystemFormatters() throws {
        // 1 000 003 s steps reach every month, leap days and century years included
        for i in 0..<5000 {
            let ms = (i * 1_000_003 % 4_200_000_000) * 1000 + i * 37 % 1000
            let date = Date(timeIntervalSince1970: Double(ms) / 1000)
            for s in [Day.iso.string(from: date), Day.isoPlain.string(from: date)] {
                let quick = try #require(Day.utc(s))
                let system = try #require(Day.iso.date(from: s) ?? Day.isoPlain.date(from: s))
                #expect(abs(quick.timeIntervalSince(system)) < 0.0001, "\(s)")
            }
        }
        for s in ["1970-01-01T00:00:00Z", "2000-02-29T23:59:59.999Z", "2024-02-29T00:00:00Z", "2100-03-01T00:00:00Z"] {
            let quick = try #require(Day.utc(s))
            let system = try #require(Day.iso.date(from: s) ?? Day.isoPlain.date(from: s))
            #expect(abs(quick.timeIntervalSince(system)) < 0.0001, "\(s)")
        }
        // Left to the formatters
        for s in ["", "2026-05-01", "2026-05-01T10:00:00+02:00", "2026-02-29T10:00:00Z", "2100-02-29T10:00:00Z",
                  "2026-13-01T10:00:00Z", "2026-05-01T24:00:00Z", "2026-05-01T10:00:60Z", "2026-05-01T10:00:00.12aZ",
                  "2026-05-01 10:00:00Z", "2026-05-01T10:00:00.123456Z", "２026-05-01T10:00Z"] {
            #expect(Day.utc(s) == nil, "\(s)")
        }
        #expect(Day.parse("2026-05-01T10:00:00+02:00") == Day.parse("2026-05-01T08:00:00Z"))
    }

    @Test func claudeLogDedupesStreamedMessages() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ember-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func line(_ out: Int) -> String {
            #"{"type":"assistant","timestamp":"2026-05-01T10:00:00.000Z","sessionId":"s1","cwd":"/Users/me/work/demo","requestId":"r1","message":{"id":"m1","model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":\#(out),"cache_read_input_tokens":5,"cache_creation_input_tokens":2}}}"#
        }
        let user = #"{"type":"user","timestamp":"2026-05-01T10:00:01.000Z"}"#
        let f = dir.appendingPathComponent("a.jsonl")
        try [line(3), user, line(40)].joined(separator: "\n").write(to: f, atomically: true, encoding: .utf8)
        let es = ClaudeCode.parse(data: try Data(contentsOf: f))
        #expect(es.count == 1)
        #expect(es[0].output == 40)
        #expect(es[0].session == "s1")
        #expect(es[0].project == "demo")
    }

    @Test func latestSessionPicksNewestAndSums() {
        func e(_ ts: Double, _ s: String) -> Entry {
            Entry(key: "\(ts)\(s)", ts: ts, model: "claude-sonnet-4-5", project: "p", input: 100, output: 100, cacheRead: 0, cacheWrite: 0, session: s)
        }
        let s = SessionInfo.all(from: [e(10, "a"), e(20, "b"), e(30, "b"), e(5, "a")]).first
        #expect(s?.messages == 2)
        #expect(s?.tokens == 400)
        #expect(s?.active == 10)
        #expect(SessionInfo.all(from: []).isEmpty)
    }

    @Test func activeTimeLeavesBreaksOut() {
        #expect(SessionInfo.activeTime([]) == 0)
        #expect(SessionInfo.activeTime([100]) == 0)
        // Out of order, with a 10 min break, then weeks without a message.
        #expect(SessionInfo.activeTime([0, 599, 1199, 300, 3_000_000, 3_000_060]) == 599 + 60)
    }

    @Test func versionComparison() {
        #expect(Updater.newer("0.4.0", than: "0.3.1"))
        #expect(!Updater.newer("0.3.1", than: "0.3.1"))
        #expect(Updater.newer("1.0", than: "0.9.9"))
    }
}

// MARK: - Parser fixtures

@Suite struct ParserFixtureTests {
    @Test func claudeLinesSkipNoiseAndSynthetic() {
        let ok = #"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","cwd":"/a/b/proj","requestId":"r","message":{"id":"m","model":"claude-opus-4-1","usage":{"input_tokens":1,"output_tokens":2}}}"#
        let synthetic = #"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","message":{"id":"s","model":"<synthetic>","usage":{"input_tokens":1}}}"#
        let broken = #"{"type":"assistant","usage" "#
        let es = ClaudeCode.parse(lines: lines([broken, synthetic, ok, "", "not json"].joined(separator: "\n")))
        #expect(es.count == 1)
        #expect(es.first?.model == "claude-opus-4-1")
        #expect(es.first?.project == "proj")
    }

    @Test func codexTotalsAndQuota() {
        let path = "/x/rollout-2026-05-01T10-00-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl.zst"
        let fixture = [
            #"{"timestamp":"2026-05-01T10:00:00Z","type":"session_meta","payload":{"cwd":"/w/codexproj"}}"#,
            #"{"timestamp":"2026-05-01T10:00:01Z","type":"turn_context","payload":{"model":"gpt-5-codex"}}"#,
            #"{"timestamp":"2026-05-01T10:00:02Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":40,"output_tokens":7}}}}"#,
            #"{"timestamp":"2026-05-01T10:05:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":300,"cached_input_tokens":100,"output_tokens":20}},"rate_limits":{"primary":{"used_percent":12,"window_minutes":300},"secondary":{"used_percent":3.5,"window_minutes":10080}}}}"#,
        ].joined(separator: "\n")
        let es = Codex.parse(lines: lines(fixture), path: path)
        let usage = es.filter { $0.key.hasPrefix("codex|") }
        let id = "codex|0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b"
        #expect(usage.map(\.key) == [id + "|0", id + "|1"])
        #expect(usage.allSatisfy { $0.model == "gpt-5-codex" && $0.project == "codexproj" && $0.dir == "/w/codexproj" })
        #expect(usage.map(\.input) == [60, 140] && usage.map(\.cacheRead) == [40, 60] && usage.map(\.output) == [7, 13])
        #expect(usage.map(\.ts) == ["2026-05-01T10:00:02Z", "2026-05-01T10:05:00Z"].map { Day.parse($0)!.timeIntervalSince1970 })
        #expect(es.contains { $0.key.hasPrefix("quota|") })   // integer used_percent accepted
        #expect(Codex.parse(lines: lines(#"{"type":"session_meta","payload":{}}"#), path: path).isEmpty)
    }

    private let rollout = "/x/rollout-2026-05-01T10-00-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl"
    private func tokens(_ time: String, _ input: Int, _ output: Int, last: Int? = nil) -> String {
        let l = last.map { #","last_token_usage":{"input_tokens":\#($0),"output_tokens":1}"# } ?? ""
        return #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"output_tokens":\#(output)}\#(l)}}}"#
    }
    private func turn(_ model: String) -> String { #"{"type":"turn_context","payload":{"model":"\#(model)"}}"# }

    @Test func codexSplitsASessionByDayAndModel() {
        let es = Codex.parse(lines: lines([
            #"{"type":"session_meta","payload":{"cwd":"/w/child"}}"#,
            #"{"type":"session_meta","payload":{"cwd":"/w/parent"}}"#,
            tokens("2026-05-01T10:00:00Z", 10, 1),   // before the first model is known
            turn("model-a"),
            tokens("2026-05-01T11:00:00Z", 30, 3),
            tokens("2026-05-01T11:00:01Z", 30, 3),   // repeated
            turn("model-b"),
            tokens("2026-05-02T10:00:00Z", 100, 10),
        ].joined(separator: "\n")), path: rollout)
        #expect(es.map(\.input) == [10, 20, 70] && es.map(\.output) == [1, 2, 7])
        #expect(es.map(\.model) == ["model-a", "model-a", "model-b"])
        #expect(es[2].ts - es[0].ts == 86_400)
        #expect(es.allSatisfy { $0.dir == "/w/child" })
        #expect(Set(es.map(\.key)).count == 3)
    }

    @Test func codexTotalsCanStartOver() {
        let es = Codex.parse(lines: lines([
            tokens("2026-05-01T10:00:00Z", 100, 10),
            tokens("2026-05-01T10:01:00Z", 40, 4, last: 5),
            tokens("2026-05-01T10:02:00Z", 50, 5),
            tokens("2026-05-01T10:03:00Z", 20, 2),
        ].joined(separator: "\n")), path: rollout)
        #expect(es.map(\.input) == [100, 5, 10, 20])
        #expect(es.allSatisfy { $0.model == "gpt-5" && $0.dir == nil })
    }

    @Test func codexKeepsAQuotaWithoutUsage() {
        let es = Codex.parse(lines: lines(
            #"{"timestamp":"2026-05-01T10:00:00Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"used_percent":12,"window_minutes":300}}}}"#
        ), path: rollout)
        #expect(es.map(\.key) == ["quota|" + rollout])
    }

    @Test func codexKeepsTheMostDetailedVersionOfASession() {
        func e(_ key: String, estimated: Bool = false) -> Entry {
            Entry(key: key, ts: 0, model: "m", project: "p", input: 1, output: 1, cacheRead: 0, cacheWrite: 0, estimated: estimated)
        }
        let kept = Codex.mostDetailed([e("codex|a|0"), e("codex|a|1"), e("codex|a"), e("codex|b"), e("codex|c", estimated: true)])
        #expect(kept.map(\.key) == ["codex|a|0", "codex|a|1", "codex|b", "codex|c"])
    }

    @Test func codexSaysWhatItCouldNotRead() throws {
        #expect(Codex.warning(unread: [], database: true, zstd: false) == nil)
        let missing = try #require(Codex.warning(unread: ["a.jsonl.zst", "b.jsonl.zst"], database: true, zstd: false))
        #expect(missing.contains("2 sessions compressées") && missing.contains("brew install zstd"))
        #expect(!missing.contains("lecture impossible"))
        let damaged = try #require(Codex.warning(unread: ["a.jsonl.zst"], database: false, zstd: true))
        #expect(damaged.hasPrefix("Un journal et la base locale") && !damaged.contains("brew"))
        #expect(unreadWarning(0) == nil)
    }

    @Test func geminiKeysAreStableWithoutIds() throws {
        let json = #"""
        {"sessionId":"sess-1","messages":[
          {"type":"user","timestamp":"2026-05-01T10:00:00Z"},
          {"type":"gemini","timestamp":"2026-05-01T10:00:01Z","model":"gemini-2.5-pro","tokens":{"input":50,"cached":10,"output":5,"thoughts":3,"tool":1}},
          {"type":"gemini","id":"abc","timestamp":"2026-05-01T10:00:02Z","tokens":{"input":1,"output":1}}
        ]}
        """#
        let path = "/u/.gemini/tmp/myproj/chats/session-1.json"
        let a = try #require(GeminiCLI.parse(data: Data(json.utf8), path: path))
        let b = try #require(GeminiCLI.parse(data: Data(json.utf8), path: path))
        #expect(a.count == 2)
        #expect(a.map(\.key) == b.map(\.key))
        #expect(a[0].key == "gemini|sess-1#1@2026-05-01T10:00:01Z")
        #expect(a[1].key == "gemini|abc")
        #expect(a[0].input == 41 && a[0].cacheRead == 10 && a[0].output == 8)  // tool results are input
        #expect(a[0].project == "myproj")
        #expect(GeminiCLI.parse(data: Data("[]".utf8), path: path)?.isEmpty == true)
        // Read while Gemini is writing it: not the same as a chat without usage.
        #expect(GeminiCLI.parse(data: Data(json.utf8.dropLast(20)), path: path) == nil)
        #expect(GeminiCLI.parse(data: Data(), path: path) == nil)
        let named = try #require(GeminiCLI.parse(data: Data(json.utf8), path: path, dir: "/w/app"))
        #expect(named.allSatisfy { $0.project == "app" && $0.dir == "/w/app" })
    }

    private func geminiMessage(_ id: String, output: Int?) -> String {
        let tokens = output.map { #","tokens":{"input":50,"cached":10,"output":\#($0),"thoughts":3,"tool":1}"# } ?? ""
        return #"{"id":"\#(id)","type":"gemini","timestamp":"2026-05-01T10:00:01.000Z","model":"gemini-2.5-pro"\#(tokens)}"#
    }

    @Test func otherAgentsHaveTheirOwnSessions() throws {
        // Codex: the thread is in the key, whether the usage is known event by event or only as a total.
        #expect(Codex.session("codex|t1|0") == "t1" && Codex.session("codex|t2") == "t2" && Codex.session("codex") == nil)
        func e(_ key: String, _ ts: Double, _ session: String) -> Entry {
            Entry(key: key, ts: ts, model: "gpt-5", project: "p", input: 100, output: 50, cacheRead: 0, cacheWrite: 0,
                  session: session, dir: "/w/p")
        }
        let codex = SessionInfo.all(from: [e("codex|t1|0", 10, "t1"), e("codex|t1|1", 70, "t1"), e("codex|t2", 40, "t2")],
                                    provider: "codex", names: ProjectNames(["/w/p"]))
        #expect(codex.map(\.id) == ["t1", "t2"] && codex.allSatisfy { $0.provider == "codex" && $0.projectKey == "/w/p" })
        #expect(codex[0].messages == 2 && codex[0].tokens == 300 && codex[0].active == 60)
        #expect(SessionInfo.providers == ["claude", "codex", "gemini", "mistral"])

        // Gemini: the chat id, also in a log resumed from a `.json`, whose first line names the chat.
        let json = #"{"sessionId":"chat-1","messages":[\#(geminiMessage("a", output: 5))]}"#
        let old = try #require(GeminiCLI.parse(data: Data(json.utf8), path: "/u/.gemini/tmp/p/chats/session-1.json"))
        #expect(old.map(\.session) == ["chat-1"])
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("session-2.jsonl")
        try ([#"{"sessionId":"chat-1","projectHash":"h"}"#, geminiMessage("b", output: 6)].joined(separator: "\n") + "\n")
            .write(to: log, atomically: false, encoding: .utf8)
        let resumed = try Data(contentsOf: log)
        #expect(GeminiCLI.parse(log: resumed, path: log.path).map(\.session) == ["chat-1"])
        // Without a readable first line, the name of the file.
        let bare = dir.appendingPathComponent("session-3.jsonl")
        try (geminiMessage("c", output: 1) + "\n").write(to: bare, atomically: false, encoding: .utf8)
        #expect(GeminiCLI.logSession(bare.path) == "session-3")
        #expect(GeminiCLI.logSession(dir.appendingPathComponent("absent.jsonl").path) == "absent")
    }

    @Test func geminiLogsKeepEveryTokenUsed() throws {
        let log = [
            #"{"sessionId":"s","projectHash":"h","messages":[\#(geminiMessage("first", output: 1))]}"#,
            geminiMessage("a", output: nil), geminiMessage("a", output: 5),   // written again with its tokens
            geminiMessage("a", output: nil),                                  // and once more without them
            geminiMessage("b", output: 6), #"{"$rewindTo":"a"}"#,             // removed from the chat, but used
            #"{"$set":{"messages":[\#(geminiMessage("a", output: 5)),\#(geminiMessage("c", output: 7))]}}"#,
            #"{"id":"a","$patch":{"tokens":1},"type":"gemini"}"#,
            #"{"type":"user","id":"u","content":"\"tokens\""}"#, "{broken \"tokens\"", "",
        ].joined(separator: "\n")
        let path = "/u/.gemini/tmp/myproj/chats/parent/sub.jsonl"
        let es = GeminiCLI.parse(log: Data(log.utf8), path: path, dir: nil).sorted { $0.key < $1.key }
        #expect(es.map(\.key) == ["gemini|a", "gemini|b", "gemini|c", "gemini|first"])
        #expect(es.map(\.output) == [8, 9, 10, 4])
        #expect(es.allSatisfy { $0.input == 41 && $0.cacheRead == 10 && $0.project == "myproj" })
        #expect(GeminiCLI.parse(log: Data(log.utf8), path: path, dir: "/w/app").allSatisfy { $0.project == "app" && $0.dir == "/w/app" })
    }

    @Test func geminiLogsAreReadAsTheyGrowAndCountedOnceWithTheOldFile() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("session.jsonl")
        let cache = FileCache(url: dir.appendingPathComponent("c.json"))
        func read() -> [Entry] {
            cache.appendedEntries(for: log.path, parse: { GeminiCLI.parse(log: $0, path: log.path) }, merge: ClaudeCode.merge)
        }
        let second = geminiMessage("b", output: 6)
        let start = geminiMessage("a", output: nil) + "\n" + second.prefix(40)
        try start.write(to: log, atomically: false, encoding: .utf8)
        #expect(read().isEmpty)
        let h = try FileHandle(forWritingTo: log)
        try h.seekToEnd()
        try h.write(contentsOf: Data((second.dropFirst(40) + "\n" + geminiMessage("a", output: 5) + "\n").utf8))
        try h.close()
        let es = read()
        #expect(Set(es.map(\.key)) == ["gemini|a", "gemini|b"])

        let old = try #require(GeminiCLI.parse(data: Data(#"{"sessionId":"s","messages":[\#(geminiMessage("a", output: 5))]}"#.utf8),
                                               path: "/u/.gemini/tmp/p/chats/session.json"))
        #expect(old.count == 1 && cache.includingHistory(old + es, provider: "gemini").count == 2)
    }

    @Test func geminiReadsTheProjectPath() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let chat = dir.path + "/chats/session.json", root = dir.appendingPathComponent(".project_root")
        #expect(GeminiCLI.projectRoot(chat) == nil)
        try "/w/app\n".write(to: root, atomically: true, encoding: .utf8)
        #expect(GeminiCLI.projectRoot(chat) == "/w/app")
        try "app".write(to: root, atomically: true, encoding: .utf8)
        #expect(GeminiCLI.projectRoot(chat) == nil)
    }

    @Test func kiroTurnCounting() {
        #expect(KiroCLI.turns(#"{"history":[{"user":{"content":"a"},"assistant":{}},{"user":{"content":"b"},"assistant":{}}]}"#) == 2)
        #expect(KiroCLI.turns(#"{"history":[[{"content":"hi"},{"x":1}],[{"y":2}]]}"#) == 1)
        #expect(KiroCLI.turns(#"{"history":[]}"#) == 0)
        #expect(KiroCLI.turns(#"not json "user":{ and "user":{"#) == 2)   // text fallback
        #expect(KiroCLI.turns("") == 0)
    }

    @Test func lineSplitting() {
        var got: [String] = []
        forEachLine(in: Data("a\n\nb\nlast".utf8)) { got.append(String($0)) }
        #expect(got == ["a", "b", "last"])
    }

    @Test func streamLinesReadsProcessOutput() {
        var got: [String] = []
        #expect(streamLines("/usr/bin/printf", ["one\\ntwo\\n"]) { got.append(String($0)) })
        #expect(got == ["one", "two"])
        #expect(!streamLines("/usr/bin/false", []) { _ in })
    }
}

// MARK: - Projects

@Suite struct ProjectNamesTests {
    private func record(_ provider: String, _ project: String, _ key: String, _ n: Int = 1) -> UsageRecord {
        UsageRecord(provider: provider, model: "m", project: project, day: "2026-05-01", input: n, projectKey: key)
    }

    @Test func sameNameShowsJustEnoughParents() {
        let n = ProjectNames(["/a/client/site", "/a/perso/site", "/b/perso/site", "/x/solo", home, home + "/api", "/w/y/api", "—"])
        #expect(n.label("/a/client/site") == "client/site")
        #expect(n.label("/a/perso/site") == "a/perso/site" && n.label("/b/perso/site") == "b/perso/site")
        #expect(n.label("/x/solo") == "solo" && n.label(home) == "~" && n.label("—") == "—")
        #expect(n.label(home + "/api") == "~/api" && n.label("/w/y/api") == "y/api")   // not the account's name
        // One path ends with the whole other one.
        let nested = ProjectNames(["/a/app", "/b/a/app", "/app"])
        #expect(Set(["/a/app", "/b/a/app", "/app"].map(nested.label)).count == 3)
    }

    @Test func usageWithoutAFolderJoinsTheOnlyOneOfThatName() {
        let one = Store.namingProjects([record("claude", "site", "site", 1), record("claude", "site", "/a/site", 2),
                                        record("codex", "site", "/a/site", 4), record("cursor", "cursor", "cursor")])
        let site = one.filter { $0.project == "site" }
        #expect(site.allSatisfy { $0.projectKey == "/a/site" } && site.count == 2)   // one per AI, merged by day
        #expect(site.first { $0.provider == "claude" }?.input == 3)
        #expect(Store.breakdown(one, by: \.projectKey, name: \.project) { Double($0.input) }.map(\.name) == ["site", "cursor"])

        let two = Store.namingProjects([record("claude", "site", "site"), record("claude", "site", "/a/site"),
                                        record("claude", "site", "/b/site"), record("cursor", "cursor", "cursor"),
                                        record("claude", "cursor", "/a/cursor")])
        #expect(Set(two.map(\.project)) == ["site (dossier inconnu)", "a/site", "b/site", "cursor (dossier inconnu)", "cursor"])
        #expect(Set(two.map(\.id)).count == two.count)
    }

    @Test func aTrailingSlashIsTheSameFolder() {
        #expect(ProjectNames.key(dir: "/a/site/", name: "site") == "/a/site")
        #expect(ProjectNames.key(dir: "/", name: "/") == "/")
        #expect(ProjectNames.key(dir: nil, name: "site") == "site")
        #expect(ProjectNames.key(dir: "", name: "—") == "—")
    }

    @Test func entriesKeepTheirFolderUpToTheRecordsAndSessions() {
        func e(_ k: String, _ dir: String?, _ ts: Double, _ s: String) -> Entry {
            Entry(key: k, ts: ts, model: "claude-sonnet-4-5", project: "site", input: 1, output: 0, cacheRead: 0, cacheWrite: 0,
                  session: s, dir: dir)
        }
        let es = [e("1", "/a/site", 1, "s1"), e("2", "/b/site", 2, "s2"), e("3", nil, 3, "s3")]
        let (recs, _) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
        #expect(Set(recs.map(\.project)) == ["a/site", "b/site", "site (dossier inconnu)"])
        let sessions = SessionInfo.all(from: es, names: ProjectNames(recs.map(\.projectKey)))
        #expect(sessions.map(\.project) == ["site (dossier inconnu)", "b/site", "a/site"])
    }
}
