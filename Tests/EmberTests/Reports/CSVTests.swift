import Foundation
import Testing

@testable import Ember

@Suite struct CSVTests {
    @Test func plainFieldsUntouched() {
        #expect(Store.csvField("claude-sonnet-4-5") == "claude-sonnet-4-5")
        #expect(Store.csvField("") == "")
        #expect(Store.csvField("-12.5") == "-12.5")   // negative numbers stay numbers
    }

    @Test func quotingRules() {
        #expect(Store.csvField("a,b") == "\"a,b\"")
        #expect(Store.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(Store.csvField("two\nlines") == "\"two\nlines\"")
        #expect(Store.csvField("cr\rhere") == "\"cr\rhere\"")
    }

    @Test func formulaInjectionNeutralised() {
        #expect(Store.csvField("=SUM(A1)") == "'=SUM(A1)")
        #expect(Store.csvField("+cmd") == "'+cmd")
        #expect(Store.csvField("@x") == "'@x")
        #expect(Store.csvField("=a,b") == "\"'=a,b\"")
    }

    @Test func rowUsesCRLF() {
        #expect(Store.csvRow(["a", "b,c", "1"]) == "a,\"b,c\",1\r\n")
    }

    @Test func sessionsKeepTheirOrderAndLocalTime() throws {
        let start = Date(timeIntervalSince1970: 1_795_000_000)  // 2026-11-18 11:06:40 UTC
        func s(_ id: String, _ project: String, cost: Double) -> SessionInfo {
            SessionInfo(id: id, projectKey: "/secret/" + project, project: project, model: "claude-opus-5-5", start: start,
                        last: start.addingTimeInterval(5_400), messages: 12, tokens: 3_456, cost: cost, active: 1_530)
        }
        let paris = try #require(TimeZone(identifier: "Europe/Paris"))
        let lines = Store.sessionsCSV([s("b", "site, web", cost: 2), s("a", "=calc", cost: 0.123456)], timeZone: paris)
            .components(separatedBy: "\r\n")
        #expect(lines == [
            "session,start,last_message,project,model,messages,tokens,active_minutes,cost_usd",
            "b,2026-11-18 12:06:40,2026-11-18 13:36:40,\"site, web\",claude-opus-5-5,12,3456,25.5,2.0000",
            "a,2026-11-18 12:06:40,2026-11-18 13:36:40,'=calc,claude-opus-5-5,12,3456,25.5,0.1235",
            "",
        ])
        // The folder of a project is never written.
        #expect(!lines.joined().contains("secret"))
        #expect(Store.sessionsCSV([]) == "session,start,last_message,project,model,messages,tokens,active_minutes,cost_usd\r\n")
    }
}

@MainActor @Suite struct ExportTests {
    @Test func exportFollowsItsChoicesAndHidesFolders() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("q.json")), start: false)
        func r(_ provider: String, _ day: String, _ model: String, _ project: String) -> UsageRecord {
            UsageRecord(provider: provider, model: model, project: project, day: day, input: 1, projectKey: "/secret/path/" + project)
        }
        store.records = [r("codex", "2026-05-03", "m2", "site"), r("claude", "2026-05-02", "m1", "site"),
                         r("claude", "2026-05-01", "m1", "api")]
        func rows(_ s: String) -> [Substring] { s.split(whereSeparator: \.isNewline) }
        let all = store.csv(store.filtered(ExportOptions().filter))
        #expect(rows(all).count == 4 && !all.contains("/secret"))
        #expect(rows(all)[1].hasPrefix("2026-05-01"))   // oldest first
        let one = ExportOptions(provider: "claude", project: "/secret/path/site")
        #expect(rows(store.csv(store.filtered(one.filter))).count == 2)
        one.period = Period(range: .custom, from: try #require(Day.date("2026-05-03")), to: try #require(Day.date("2026-05-04")))
        #expect(store.filtered(one.filter).isEmpty)
        one.provider = nil
        #expect(store.filtered(one.filter).map(\.provider) == ["codex"])
    }
}
