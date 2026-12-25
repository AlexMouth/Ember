import AppKit
import Foundation
import SQLite3
import Testing

@testable import Ember

@Suite struct SessionNotesTests {
    private let id = "0b0e7c2e-1111-4222-8333-444455556666"

    private func usage(_ n: Int, cwd: String = "/w/site") -> String {
        #"{"type":"assistant","timestamp":"2026-12-01T10:0\#(n):00.000Z","sessionId":"\#(id)","cwd":"\#(cwd)","requestId":"r\#(n)","message":{"id":"m\#(n)","model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":5}}}"# + "\n"
    }
    private func named(_ t: String, _ session: String? = nil) -> String { #"{"type":"custom-title","customTitle":"\#(t)","sessionId":"\#(session ?? id)"}"# + "\n" }
    private func auto(_ t: String) -> String { #"{"type":"ai-title","aiTitle":"\#(t)","sessionId":"\#(id)"}"# + "\n" }

    private func read(_ text: String) -> (entries: [Entry], title: String?) {
        var es = ClaudeCode.parse(data: Data(text.utf8), titlesOf: id)
        let notes = SessionTitle.take(from: &es)
        return (es, notes[id]?.title)
    }

    private func session(_ sid: String? = nil, title: String? = nil, folder: String? = "/w/site", provider: String = "claude") -> SessionInfo {
        SessionInfo(id: sid ?? id, projectKey: "/w/site", project: "site", model: "claude-sonnet-4-5", start: Date(timeIntervalSince1970: 1),
                    last: Date(timeIntervalSince1970: 2), messages: 1, tokens: 3, cost: 0.5, active: 1, provider: provider,
                    title: title, folder: folder)
    }

    @Test func theLastTitleWinsAndAGivenNameBeatsTheAutomaticOne() {
        #expect(read(usage(1)).title == nil)
        #expect(read(usage(1) + auto("Auto")).title == "Auto")
        let both = read(named("Un") + usage(1) + named("Deux") + auto("Auto"))
        #expect(both.title == "Deux")
        #expect(both.entries.count == 1 && both.entries[0].output == 5)  // a title is never counted as usage
        #expect(read(auto("Auto") + named("")).title == "Auto")
    }

    @Test func titlesOfAnotherConversationAndTextThatLooksLikeOneAreIgnored() {
        #expect(read(named("Autre", "ffffffff-1111-4222-8333-444455556666") + usage(1)).title == nil)
        #expect(read(#"{"type":"user","sessionId":"\#(id)","customTitle":"non","message":"\"custom-title\""}"# + "\n").title == nil)
        #expect(ClaudeCode.parse(data: Data(named("Un").utf8)).isEmpty)
    }

    @Test func aTitleFitsOnOneShortLine() {
        #expect(SessionTitle.clean("  Un\n titre\t long ") == "Un titre long")
        let long = SessionTitle.clean(String(repeating: "mot ", count: 500))
        #expect(long.count <= SessionTitle.maxLength && long.hasSuffix("…"))
    }

    @Test func aRenamedConversationIsReadFromTheAddedLinesAndKeptOnceDeleted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let log = dir.appendingPathComponent("logs/\(id).jsonl"), url = dir.appendingPathComponent("c.json")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        let cache = FileCache(url: url)
        func scan() -> [Entry] {
            cache.appendedEntries(for: log.path, parse: { ClaudeCode.parse(data: $0, titlesOf: id) }, merge: ClaudeCode.merge)
        }
        try (usage(1) + named("Avant")).write(to: log, atomically: true, encoding: .utf8)
        var es = scan()
        #expect(SessionTitle.take(from: &es)[id]?.title == "Avant")

        let h = try FileHandle(forWritingTo: log)
        try h.seekToEnd(); try h.write(contentsOf: Data((usage(2) + named("Après")).utf8)); try h.close()
        es = scan()
        #expect(SessionTitle.take(from: &es)[id]?.title == "Après" && es.count == 2)

        // The log is deleted: the title stays with its usage, even after a relaunch.
        cache.prune(keeping: [], prefix: dir.path + "/logs", provider: "claude")
        cache.save()
        es = FileCache(url: url).includingHistory([], provider: "claude")
        #expect(SessionTitle.take(from: &es)[id]?.title == "Après" && es.count == 2)
    }

    @Test func aNewTitleRefreshesTheList() {
        let parts = ProviderParts(), names = ProjectNames(["/w/site"])
        let es = read(usage(1)).entries
        func title(_ t: String) -> String? {
            parts.sessions("claude", entries: es, names: names, keys: ["/w/site"], notes: [id: SessionNote(title: t)]).first?.title
        }
        #expect(title("Avant") == "Avant" && title("Après") == "Après")
    }

    @Test func codexNamesComeFromItsDatabase() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        func titles(_ file: String, _ sql: String) throws -> [String: SessionNote] {
            let db = dir.appendingPathComponent(file).path
            var handle: OpaquePointer?
            #expect(sqlite3_open(db, &handle) == SQLITE_OK && sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
            sqlite3_close(handle)
            var es = Codex.titles(db)
            let notes = SessionTitle.take(from: &es)
            #expect(es.isEmpty)
            return notes
        }
        let new = try titles("new", "create table threads(id, name, title); insert into threads values('a','Nom','long'),('b',null,'Titre'),('c','','')")
        #expect(new["a"]?.title == "Nom" && new["b"]?.title == "Titre" && new["c"] == nil)
        #expect(try titles("old", "create table threads(id, title); insert into threads values('a','Titre')")["a"]?.title == "Titre")
        #expect(try titles("bare", "create table threads(id)").isEmpty)
    }

    @Test func theFolderIsTheOneTheConversationStartedIn() {
        #expect(SessionResume.logFolder("/Users/a/Mon Café_1.2") == "-Users-a-Mon-Caf--1-2")
        let dirs: Set = ["/w/site/sub", "/w/site", "/tmp"]
        #expect(SessionResume.folder(log: "/x/projects/-w-site/\(id).jsonl", dirs: dirs) == "/w/site")
        #expect(SessionResume.folder(log: "/x/projects/-w-other/\(id).jsonl", dirs: dirs) == nil)
        let long = "/" + String(repeating: "a", count: 230)
        #expect(SessionResume.folder(log: "/x/" + SessionResume.logFolder(long).prefix(200) + "-k3x/s.jsonl", dirs: [long]) == long)
    }

    @Test func theCommandIsSafeToPaste() {
        #expect(SessionResume.command(session()) == "cd '/w/site' && claude --resume \(id)")
        #expect(SessionResume.command(session(folder: "/w/l'app $(x)")) == "cd '/w/l'\\''app $(x)' && claude --resume \(id)")
        #expect(SessionResume.command(session("x; ls")) == nil)
        #expect(SessionResume.command(session(folder: nil)) == nil)
        #expect(SessionResume.command(session(provider: "codex")) == nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        SessionResume.copy("cd x", to: board)
        #expect(board.string(forType: .string) == "cd x")
    }

    @Test func titlesAreSearchedButNotInDiscreetMode() {
        let list = [session(title: "Budget été")]
        Discreet.$forced.withValue(false) {
            #expect(SessionInfo.search(list, "ete site").count == 1 && list[0].shownTitle == "Budget été")
        }
        Discreet.$forced.withValue(true) {
            #expect(SessionInfo.search(list, "budget").isEmpty && SessionInfo.search(list, "site").count == 1)
            #expect(list[0].shownTitle == nil)
        }
    }

    @Test func theProjectIsNotRepeatedNextToTheSameTitle() {
        Discreet.$forced.withValue(false) {
            let project = session().projectTitle
            #expect(session(title: "🔥 " + project).projectBesideTitle == nil && session().projectBesideTitle == nil)
            #expect(session(title: "Budget").projectBesideTitle == project)
        }
    }

    @Test func titlesStayOutOfTheExportAndOldScansStillOpen() throws {
        #expect(!Store.sessionsCSV([session(title: "Secret")]).contains("Secret"))
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(session(title: "T"))) as? [String: Any])
        old["title"] = nil; old["folder"] = nil
        let back = try JSONDecoder().decode(SessionInfo.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(back.title == nil && back.folder == nil && back.id == id)
    }
}
