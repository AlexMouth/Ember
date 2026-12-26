import Foundation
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
