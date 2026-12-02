import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

@Suite struct PricingTests {
    @Test func knownModelHasPrice() {
        let r = UsageRecord(provider: "claude", model: "claude-sonnet-4-5", project: "", day: "2026-01-01",
                            input: 1_000_000, output: 0, cacheRead: 0, cacheWrite: 0)
        #expect(Pricing.shared.cost(r) > 0)
    }

    @Test func costScalesWithTokens() {
        func cost(_ n: Int) -> Double {
            Pricing.shared.cost(UsageRecord(provider: "claude", model: "claude-sonnet-4-5", project: "", day: "",
                                            input: n, output: n, cacheRead: n, cacheWrite: n))
        }
        #expect(abs(cost(2_000) - 2 * cost(1_000)) < 1e-9)
    }

    @Test func dateSuffixIsIgnored() {
        #expect(Pricing.shared.lookup("claude-sonnet-4-5-20250929") != nil)
    }

    @Test func unknownModelIsFree() {
        let r = UsageRecord(provider: "x", model: "totally-unknown-model", project: "", day: "", input: 5_000, output: 5_000, cacheRead: 0, cacheWrite: 0)
        #expect(Pricing.shared.cost(r) == 0)
        #expect(Pricing.shared.lookup("<synthetic>") == nil)
    }
}

@Suite struct PriceBookTests {
    private let model = "anthropic/claude-sonnet-4-5"
    private func p(_ input: Double) -> Price { Price(input: input, output: input * 5, cacheRead: 0, cacheWrite: 0) }
    private func day(_ s: String) -> Date { Day.date(s)!.addingTimeInterval(12 * 3600) }
    private func record(_ day: String, _ model: String = "claude-sonnet-4-5") -> UsageRecord {
        UsageRecord(provider: "claude", model: model, project: "", day: day, input: 1_000_000, output: 0, cacheRead: 0, cacheWrite: 0)
    }

    @Test func pastDaysKeepTheirPrice() {
        var b = PriceBook()
        b.merge(["m": p(3), "gone": p(1)], day: "2026-10-01")
        b.merge(["m": p(4)], day: "2026-11-01")
        #expect(b.prices["m"] == [DatedPrice(from: "", price: p(3)), DatedPrice(from: "2026-11-01", price: p(4))])
        #expect(b.prices["gone"]?.last?.price == p(1), "a model no longer listed keeps its price")
        for (day, price) in [("2020-01-01", 3.0), ("2026-10-31", 3), ("2026-11-01", 4), ("2027-01-01", 4), ("", 4)] {
            #expect(PriceBook.price(b.prices["m"]!, on: day) == p(price), "\(day)")
        }
    }

    @Test func olderTablesOnlyAddMissingModels() {
        var b = PriceBook()
        b.merge(["m": p(4)], day: "2026-11-01")
        b.merge(["m": p(3), "old": p(1)], day: "2026-10-01")
        #expect(b.prices["m"] == [DatedPrice(from: "", price: p(4))])
        #expect(b.prices["old"] == [DatedPrice(from: "", price: p(1))])
        #expect(b.day == "2026-11-01")
    }

    @Test func aPriceCorrectedTheSameDayIsReplaced() {
        var b = PriceBook()
        b.merge(["m": p(3)], day: "2026-10-01")
        b.merge(["m": p(30)], day: "2026-11-01")
        b.merge(["m": p(4)], day: "2026-11-01")
        #expect(b.prices["m"]?.map(\.price) == [p(3), p(4)])
        b.merge(["m": p(3)], day: "2026-11-01")
        #expect(b.prices["m"] == [DatedPrice(from: "", price: p(3))])
    }

    @Test func aPaidModelNeverBecomesFree() {
        var b = PriceBook()
        b.merge(["paid": p(3), "free": p(0)], day: "2026-10-01")
        b.merge(["paid": p(0), "free": p(2)], day: "2026-11-01")
        #expect(b.prices["paid"]?.map(\.price) == [p(3)])
        #expect(b.prices["free"]?.map(\.price) == [p(0), p(2)])
    }

    // MARK: models.dev

    private func api(_ makers: [String], input: String = "3") -> Data {
        let body = makers.map { #""\#($0)":{"models":{"Big-1":{"cost":{"input":\#(input),"output":15}},"none":{}}}"# }
        return Data("{\(body.joined(separator: ","))}".utf8)
    }

    @Test func readsOnlyCompleteAnswers() {
        let main = ["anthropic", "openai", "google"]
        let t = PriceBook.parse(api(main + ["a-reseller"]))
        #expect(t?.count == 3)
        #expect(t?["anthropic/big-1"] == Price(input: 3, output: 15, cacheRead: 0, cacheWrite: 0))
        #expect(PriceBook.parse(api(["anthropic", "openai"])) == nil)
        for bad in ["-1", "99999", "true", "\"3\""] { #expect(PriceBook.parse(api(main, input: bad)) == nil, "\(bad)") }
        #expect(PriceBook.parse(Data("<html>".utf8)) == nil)
    }

    @Test func readsEveryKindOfResponse() {
        let ok = api(["anthropic", "openai", "google"])
        if case .unchanged = PriceDownload.read(Data(), status: 304, etag: nil) {} else { Issue.record("304") }
        if case .table(let t, let tag) = PriceDownload.read(ok, status: 200, etag: "v1") {
            #expect(t.count == 3 && tag == "v1")
        } else { Issue.record("200") }
        for (data, status) in [(ok, 500), (Data("{}".utf8), 200)] {
            if case .failed = PriceDownload.read(data, status: status, etag: nil) {} else { Issue.record("\(status)") }
        }
    }

    // MARK: Pricing

    @Test func downloadedPricesApplyFromTheirDayAndSurviveARestart() throws {
        let path = try tempDir().appendingPathComponent("price-history.json").path
        let pricing = Pricing(overridesPath: nil, historyPath: path)
        let old = pricing.cost(record("2026-11-30"))  // memoized before the new price
        #expect(old > 0)
        #expect(pricing.apply(.table([model: p(100)], etag: "v1"), now: day("2030-01-02")))
        #expect(pricing.cost(record("2030-01-01")) == old)
        #expect(pricing.cost(record("2030-01-02")) == 100)
        #expect(pricing.lookup("claude-sonnet-4-5")?.price == p(100))

        let again = Pricing(overridesPath: nil, historyPath: path)
        #expect(again.cost(record("2030-01-01")) == old && again.cost(record("2030-01-02")) == 100)
        #expect(again.checked.etag == "v1")
        #expect(!again.apply(.unchanged, now: day("2030-01-03")))
        #expect(again.checked.date == day("2030-01-03") && again.checked.etag == "v1")
        #expect(!again.apply(.failed("x"), now: day("2030-01-04")))
        #expect(again.checked.date == day("2030-01-03"), "a failure is not a check")
    }

    @Test func customPricesApplyToEveryDay() throws {
        let dir = try tempDir()
        let custom = dir.appendingPathComponent("custom.json")
        try Data(#"{"claude-sonnet-4-5": [7, 7, 7, 7]}"#.utf8).write(to: custom)
        let pricing = Pricing(overridesPath: custom.path, historyPath: dir.appendingPathComponent("h.json").path)
        pricing.apply(.table([model: p(100)], etag: nil), now: day("2030-01-02"))
        #expect(pricing.cost(record("2020-01-01")) == 7 && pricing.cost(record("2030-01-03")) == 7)
    }

    @Test func anInvalidHistoryIsSetAside() throws {
        let dir = try tempDir(), file = dir.appendingPathComponent("price-history.json")
        try Data("pas du json".utf8).write(to: file)
        let pricing = Pricing(overridesPath: nil, historyPath: file.path)
        pricing.saveHistory()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let aside = try #require(names.first { $0.hasPrefix("price-history-illisible-") })
        #expect(try String(contentsOf: dir.appendingPathComponent(aside), encoding: .utf8) == "pas du json")
        #expect(try JSONDecoder().decode(PriceBook.self, from: Data(contentsOf: file)).prices[model] != nil)
    }

    @Test(arguments: [true, false])
    func anUnreadableHistoryIsKeptThenUsed(download: Bool) throws {
        let file = try tempDir().appendingPathComponent("price-history.json")
        Pricing(overridesPath: nil, historyPath: file.path).apply(.table([model: p(100)], etag: "v1"), now: day("2030-01-02"))
        let saved = try Data(contentsOf: file)
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let pricing = Pricing(overridesPath: nil, historyPath: file.path)
        pricing.apply(.table(["openai/new": p(2)], etag: "v2"), now: day("2030-01-03"))
        #expect(pricing.lookup("new")?.price == p(2))
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try Data(contentsOf: file) == saved)

        #expect(download ? pricing.apply(.unchanged, now: day("2030-01-04")) : pricing.saveHistory())
        #expect(pricing.lookup("claude-sonnet-4-5")?.price == p(100))
        let book = try JSONDecoder().decode(PriceBook.self, from: Data(contentsOf: file))
        #expect(book.prices[model]?.last == DatedPrice(from: "2030-01-02", price: p(100)))
        #expect(book.prices["openai/new"] != nil)
    }

    @Test func modelsWithoutAPriceAreListedOnce() {
        let pricing = Pricing(overridesPath: nil)
        var empty = record("", "another-unknown")
        empty.input = 0
        let gaps = PriceGaps([record("a", "unknown-b"), record("b", "unknown-b"), record("", "unknown-a"), record("", "<synthetic>"),
                              record("", ""), record(""), record("", "claude-opus-99"), empty], lookup: pricing.lookup)
        #expect(gaps.missing == ["unknown-a", "unknown-b"])
        #expect(gaps.approximate == ["claude-opus-99"])
    }
}

@Suite struct QuotaTests {
    private func info(used: Double, hoursElapsed: Double, window: String = "5 h") -> QuotaInfo {
        let mins = Double(QuotaMath.minutes(window))
        let reset = Date().addingTimeInterval(mins * 60 - hoursElapsed * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: window, usedPercent: used, resetsAt: reset, source: "live"), samples: [])
    }

    @Test func labelMinutes() {
        #expect(QuotaMath.minutes("5 h") == 300)
        #expect(QuotaMath.minutes("7 j") == 10_080)
        #expect(QuotaMath.label(minutes: 300) == "5 h")
    }

    @Test func evenBurnIsOnPace() {
        let i = info(used: 50, hoursElapsed: 2.5)
        #expect(abs(i.ahead) < 1)
        #expect(!i.willRunOut)
    }

    @Test func fastBurnRunsOut() {
        let i = info(used: 80, hoursElapsed: 2)
        #expect(i.willRunOut)
        #expect((i.projected ?? 0) < 0)
    }

    // MARK: 5 h session estimate

    /// Three past sessions at $0.20 per point, the last one resetting at t = 600 000.
    private var pastSamples: [QuotaSample] {
        [200_400.0, 400_200, 600_000].map {
            QuotaSample(provider: "claude", label: "5 h", t: $0 - 60, used: 10, resets: $0, src: "live")
        }
    }
    private let pastCosts: [(ts: Double, cost: Double)] = [200_400.0, 400_200, 600_000].map { ($0 - 3_600, 2) }

    @Test func noMessageSinceResetMeansNoOpenSession() {
        let e = SessionEstimate.make(samples: pastSamples, costs: pastCosts, now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func openSessionIsEstimatedFromSpend() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 609_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 610_000))
        #expect(abs((e.used ?? -1) - 20) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 604_800 + 18_000))  // first message rounded down to 10 min
    }

    @Test func messageAfterTheSessionEndsOpensANewOne() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 623_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 624_000))
        #expect(abs((e.used ?? -1) - 5) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 622_800 + 18_000))
        // Past its own end, that session is closed too.
        #expect(SessionEstimate.make(samples: pastSamples, costs: costs, now: 650_000)?.resetsAt == nil)
    }

    @Test func weeklyOnlyReadingMeansNoSessionWasOpen() {
        let weekly = QuotaSample(provider: "claude", label: "7 j", t: 606_000, used: 22, resets: 900_000, src: "live")
        let e = SessionEstimate.make(samples: pastSamples + [weekly], costs: pastCosts + [(ts: 605_000, cost: 3)], now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func estimateNeedsEnoughHistory() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3)]
        let e = try #require(SessionEstimate.make(samples: Array(pastSamples.suffix(1)), costs: costs, now: 610_000))
        #expect(e.used == nil && e.resetsAt != nil)
        #expect(SessionEstimate.make(samples: [], costs: costs, now: 610_000) == nil)
    }

    // MARK: stale readings

    private func weekly(readings: [(age: Double, src: String)], source: String = "live") -> QuotaInfo {
        let now = Date().timeIntervalSince1970, reset = now + 3 * 86_400
        let s = readings.map { QuotaSample(provider: "claude", label: "7 j", t: now - $0.age, used: 22, resets: reset, src: $0.src) }
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: "7 j", usedPercent: 22,
                                        resetsAt: Date(timeIntervalSince1970: reset), source: source), samples: s)
    }

    @Test func recentReadingIsNotStale() {
        let i = weekly(readings: [(600, "live")])
        #expect(!i.isStale && i.projected != nil)
        #expect(i.series.last?.0 == i.now)
    }

    @Test func aPointIsAddedOnlyWhereTheSeriesCrossesThePace() {
        let now = Date().timeIntervalSince1970
        func info(_ readings: [(hoursAgo: Double, used: Double)]) -> QuotaInfo {
            QuotaInfo(q: QuotaWindow(provider: "test", label: "5 h", usedPercent: readings.last!.used,
                                     resetsAt: Date(timeIntervalSince1970: now + 3600), source: "live"),
                      samples: readings.map { QuotaSample(provider: "test", label: "5 h", t: now - $0.hoursAgo * 3600, used: $0.used,
                                                          resets: now + 3600, src: "live") })
        }
        // Four hours in: more used than the even pace at one hour (20 %), less at four (80 %).
        let crossing = info([(3, 40), (0.01, 60)])
        let added = crossing.seriesAndCrossings.filter { p in !crossing.series.contains { $0.0 == p.0 } }
        #expect(added.count == 1)
        if let p = added.first {
            #expect(abs(p.1 - crossing.pace(at: p.0)) < 0.001)
            #expect(p.0.timeIntervalSince1970 > now - 3 * 3600 && p.0.timeIntervalSince1970 < now)
        }
        let ahead = info([(3, 40), (0.01, 90)])
        #expect(ahead.seriesAndCrossings.count == ahead.series.count)
    }

    @Test func oldReadingHasNoProjectionNorFlatTail() {
        let i = weekly(readings: [(90_000, "live"), (86_400, "live")])
        #expect(i.isStale && i.projected == nil && !i.willRunOut)
        #expect(i.series.last?.0 == i.readAt)
        #expect(i.remaining == 78)
    }

    @Test func reconstructedPointsAreNotReadings() {
        #expect(weekly(readings: [(86_400, "live"), (60, "reconstitué")]).isStale)
        #expect(weekly(readings: [(60, "reconstitué")]).readAt == nil)
    }

    @Test func localLogsNeverGoStale() {
        let i = weekly(readings: [(86_400, "journal local")], source: "journal local")
        #expect(!i.isStale && i.projected != nil)
    }

    @Test func slowBurnIsAhead() {
        #expect(info(used: 10, hoursElapsed: 3).ahead > 0)
    }
}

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

// MARK: - Helpers

private func tempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ember-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func lines(_ s: String) -> [Substring] { s.split(separator: "\n") }

// MARK: - Updater

@Suite struct UpdaterTests {
    @Test func prereleaseOrdering() {
        #expect(Updater.newer("1.0", than: "1.0-beta"))
        #expect(!Updater.newer("1.0-beta", than: "1.0"))
        #expect(Updater.newer("1.0-beta.2", than: "1.0-beta.1"))
        #expect(Updater.newer("1.0-beta.10", than: "1.0-beta.9"))   // numeric, not lexical
        #expect(Updater.newer("1.0-rc", than: "1.0-beta"))
        #expect(Updater.newer("1.0-alpha.1", than: "1.0-alpha"))   // more identifiers wins
        #expect(Updater.newer("1.0-alpha", than: "1.0-1"))         // text sorts after numbers
    }

    @Test func prefixesAndBuildMetadata() {
        #expect(!Updater.newer("v0.4.2", than: "0.4.2"))
        #expect(Updater.newer("v0.4.3", than: "0.4.2"))
        #expect(!Updater.newer("0.4.2+42", than: "0.4.2+7"))
        #expect(!Updater.newer("1.0.0", than: "1"))
        #expect(Updater.newer("0.10.0", than: "0.9.9"))
    }

    @Test func menuBarAlertLevel() {
        #expect(AppDelegate.alertLevel(used: nil) == 0)
        #expect(AppDelegate.alertLevel(used: 79.9) == 0)
        #expect(AppDelegate.alertLevel(used: 80) == 1)
        #expect(AppDelegate.alertLevel(used: 94.9) == 1)
        #expect(AppDelegate.alertLevel(used: 95) == 2)
        #expect(AppDelegate.alertLevel(used: 120) == 2)
    }

    @Test func aFailedCheckKeepsTheUpdateFound() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        let found = Updater.State.available(version: "9.0", url: url)
        let failure = Updater.Found.failure("hors ligne")
        for silent in [true, false] {
            #expect(Updater.next(found, after: failure, silent: silent) == found)
            #expect(Updater.next(.idle, after: .update(version: "9.0", url: url), silent: silent) == found)
            #expect(Updater.next(.installing, after: failure, silent: silent) == .installing)
            #expect(Updater.next(.installing, after: .update(version: "9.0", url: url), silent: silent) == .installing)
            #expect(Updater.next(.upToDate, after: .nothing, silent: silent) == .upToDate)
        }
        #expect(Updater.next(.idle, after: failure, silent: true) == .idle)
        #expect(Updater.next(.checking, after: failure, silent: false) == .failed("hors ligne"))
        #expect(Updater.next(.checking, after: .nothing, silent: true) == .checking)
        #expect(Updater.next(.checking, after: .nothing, silent: false) == .upToDate)
        #expect(Updater.next(found, after: .nothing, silent: true) == .idle)  // withdrawn release
    }

    @Test func aVersionThatDidNotStartIsAlsoReportedOffline() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        func warning(_ state: Updater.State, failed: String? = "0.11.0", current: String = "0.10.0") -> String? {
            Updater.warning(failed: failed, current: current, state: state)
        }
        #expect(warning(.available(version: "0.11.0", url: url)) == "Elle n'a pas démarré. Ember est revenu à la version 0.10.0.")
        for state in [Updater.State.idle, .checking, .failed("hors ligne")] {
            #expect(warning(state) == "La version 0.11.0 n'a pas démarré. Ember est revenu à la version 0.10.0.")
            #expect(warning(state, failed: nil) == nil)
            #expect(warning(state, current: "0.11.0") == nil)   // installed since
            #expect(warning(state, current: "0.12.0") == nil)
        }
        #expect(warning(.available(version: "0.12.0", url: url)) == nil)
        #expect(warning(.upToDate) == nil)
        #expect(warning(.downloading(0.5)) == nil)
        #expect(warning(.installing) == nil)
    }

    @Test func releaseNotesAreCutIntoLines() {
        let notes = ReleaseNotes("Une phrase.\r\n\r\n**À savoir**\n- **Attention :** `rm`\n* Deux\n\n---\n<!-- caché -->\n## Titre\n**a** et **b**\n#12 corrigé\n- \n")
        #expect(notes.lines == [
            .init(kind: .text, text: "Une phrase."),
            .init(kind: .heading, text: "À savoir"),
            .init(kind: .bullet, text: "**Attention :** `rm`"),
            .init(kind: .bullet, text: "Deux"),
            .init(kind: .heading, text: "Titre"),
            .init(kind: .text, text: "**a** et **b**"),
            .init(kind: .text, text: "#12 corrigé"),
        ])
        #expect(!notes.isCut)
        for empty in [nil, "", " \n\t\r\n"] as [String?] { #expect(ReleaseNotes(empty) == ReleaseNotes()) }
    }

    @Test func longReleaseNotesAreCut() {
        let lines = ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines + 1).joined(separator: "\n"))
        #expect(lines.lines.count == ReleaseNotes.maxLines)
        #expect(lines.isCut)
        #expect(!ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines).joined(separator: "\n")).isCut)
        let long = ReleaseNotes(String(repeating: "a", count: ReleaseNotes.maxCharacters + 1))
        #expect(long.lines.map(\.text.count) == [ReleaseNotes.maxCharacters])
        #expect(long.isCut)
    }

    @Test func onlyShortReleaseNotesDoNotScroll() {
        #expect(ReleaseNotes().isShort)
        #expect(ReleaseNotes("Une correction :\n- Le calendrier").isShort)
        #expect(!ReleaseNotes(String(repeating: "- a\n", count: 5)).isShort)
        #expect(!ReleaseNotes(String(repeating: "a", count: 301)).isShort)
    }

    @Test func releaseNotesAreOnlyText() {
        let s = ReleaseNotes.styled("**Gras** [lien](https://example.com) ![image](https://example.com/a.png) https://example.com")
        #expect(String(s.characters).hasPrefix("Gras lien image"))
        #expect(s.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        #expect(s.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        // Characters that reverse the reading order are removed.
        #expect(ReleaseNotes("a\u{202E}b\u{2066}c\u{0007}d").lines.map(\.text) == ["abcd"])
    }

    @Test func signatureVerification() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let data = Data("Ember.zip contents".utf8)
        let sig = try key.signature(for: data).base64EncodedString()
        #expect(Updater.isSigned(data, signature: sig, key: pub))
        #expect(Updater.isSigned(data, signature: sig + "\n", key: pub))           // trailing newline tolerated
        #expect(!Updater.isSigned(Data("tampered".utf8), signature: sig, key: pub))   // modified archive
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(!Updater.isSigned(data, signature: sig, key: other))                 // signed by someone else
        #expect(!Updater.isSigned(data, signature: "pas du base64", key: pub))
        #expect(!Updater.isSigned(data, signature: sig))                             // not the release key
    }
}

// MARK: - Coming back to the previous version

/// Runs the real script on fake apps (shell scripts), opened by a fake `open`.
@Suite struct UpdateSwapTests {
    /// The folder has a space and characters that are special to the shell and to regular expressions.
    private struct Lab {
        let dir: URL, work: URL, app: URL, new: URL, opener: URL, log: URL

        /// `start` is what the new version does when opened, `open` what the opener does before opening anything.
        init(start: String, open: String = "") throws {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("ember-swap-\(UUID().uuidString)")
            dir = root.appendingPathComponent("Mes apps [$1] (a+b)")
            work = root.appendingPathComponent("work")
            app = dir.appendingPathComponent("Ember.app")
            new = work.appendingPathComponent("out/Ember.app")
            opener = root.appendingPathComponent("open")
            log = root.appendingPathComponent("log")
            try Self.bundle(app, "old", "")
            try Self.bundle(new, "new", start)
            try Self.script(opener, """
            echo "open $*" >> "\(log.path)"
            W=; if [ "$1" = "-W" ]; then W=1; shift; fi
            \(open)
            "$1/Contents/MacOS/Ember"
            exit 0
            """)
        }

        private static func script(_ url: URL, _ text: String) throws {
            try Data("#!/bin/sh\n\(text)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        private static func bundle(_ url: URL, _ name: String, _ start: String) throws {
            let bin = url.appendingPathComponent("Contents/MacOS")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try Data(name.utf8).write(to: url.appendingPathComponent("Contents/name"))
            try script(bin.appendingPathComponent("Ember"), "D=\"$(dirname \"$0\")/../../..\"\n" + start)
        }

        func run(pid: Int32 = 99_999_999) async throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", Updater.swapScript, "sh", app.path, new.path, work.path, String(pid), "9.0", opener.path]
            p.standardError = FileHandle.nullDevice
            try p.run()
            await Task.detached { p.waitUntilExit() }.value
        }

        var installed: String? { try? String(contentsOf: app.appendingPathComponent("Contents/name"), encoding: .utf8) }
        var opened: [String] {
            ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n")
                .map { $0.replacingOccurrences(of: app.path, with: "APP") }
        }
        /// Whatever the case, only the app is left.
        var clean: Bool {
            (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) == ["Ember.app"]
                && !FileManager.default.fileExists(atPath: work.path)
        }
    }

    /// Same renames as `Updater.confirmStart`.
    private static let confirms = #"mv "$D/.Ember-previous.app" "$D/.Ember-update.app" && rm -rf "$D/.Ember-update.app""#
    private static let back = "open APP --args --update-failed 9.0"

    @Test func keepsAVersionThatConfirms() async throws {
        let lab = try Lab(start: Self.confirms + "; sleep 1")
        try await lab.run()
        #expect(lab.installed == "new")
        #expect(lab.opened == ["open -W APP"])
        #expect(lab.clean)
    }

    @Test func comesBackWhenTheNewVersionStopsEarly() async throws {
        for start in ["exit 1", "sleep 2; kill -9 $$"] {
            let lab = try Lab(start: start)
            try await lab.run()
            #expect(lab.installed == "old")
            #expect(lab.opened == ["open -W APP", Self.back])
            #expect(lab.clean)
        }
    }

    @Test func comesBackWhenTheNewVersionCannotBeOpened() async throws {
        let lab = try Lab(start: Self.confirms, open: #"[ -n "$W" ] && exit 1"#)
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.opened == ["open -W APP", "open -W APP", "open -W APP", Self.back])
        #expect(lab.clean)
    }

    @Test func aFailureToOpenMayBeTemporary() async throws {
        let lab = try Lab(start: Self.confirms, open: #"[ -e "$0.tried" ] || { touch "$0.tried"; exit 1; }"#)
        try await lab.run()
        #expect(lab.installed == "new")
        #expect(lab.opened == ["open -W APP", "open -W APP"])
        #expect(lab.clean)
    }

    @Test func aFailedCopyKeepsTheOldVersion() async throws {
        let lab = try Lab(start: Self.confirms)
        try FileManager.default.removeItem(at: lab.new)
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.opened == ["open APP"])
        #expect(lab.clean)
    }

    @Test func leftoversOfAnOlderUpdateAreReplaced() async throws {
        let lab = try Lab(start: "exit 1")
        for url in [Updater.stage(for: lab.app), Updater.previous(for: lab.app)] {
            try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        }
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.clean)
    }

    @Test func confirmingRemovesOnlyThePreviousVersion() throws {
        let lab = try Lab(start: "")
        let fm = FileManager.default
        Updater.confirmStart(of: lab.app)  // nothing to confirm
        #expect(lab.installed == "old")
        for url in [Updater.stage(for: lab.app), Updater.previous(for: lab.app)] {
            try fm.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        }
        Updater.confirmStart(of: lab.dir.appendingPathComponent("ember"))  // not an app
        #expect(fm.fileExists(atPath: Updater.previous(for: lab.app).path))
        Updater.confirmStart(of: lab.app)
        #expect(try fm.contentsOfDirectory(atPath: lab.dir.path) == ["Ember.app"])
        #expect(lab.installed == "old")
    }

    @Test func readsTheVersionThatFailed() {
        #expect(Updater.failedVersion(in: ["Ember", "--update-failed", "9.0"]) == "9.0")
        #expect(Updater.failedVersion(in: ["Ember", "--update-failed"]) == nil)
        #expect(Updater.failedVersion(in: ["Ember"]) == nil)
    }
}

// MARK: - CSV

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
}

// MARK: - Pricing (isolated instances)

@Suite struct PricingFallbackTests {
    private func pricing(overrides: String?) throws -> (Pricing, URL) {
        let dir = try tempDir()
        let f = dir.appendingPathComponent("overrides.json")
        if let overrides { try Data(overrides.utf8).write(to: f) }
        return (Pricing(overridesPath: f.path), dir)
    }

    private func cost(_ p: Pricing, _ model: String, input: Int = 1_000_000, output: Int = 0) -> Double {
        p.cost(UsageRecord(provider: "t", model: model, project: "", day: "", input: input, output: output))
    }

    @Test func overrideWinsAndIsCaseInsensitive() throws {
        let (p, dir) = try pricing(overrides: #"{"My-Custom-Model": [2, 8, 0.5, 0], "claude-sonnet-4-5": [100, 0, 0, 0]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(abs(cost(p, "my-custom-model") - 2) < 1e-9)
        #expect(abs(cost(p, "my-custom-model", input: 0, output: 1_000_000) - 8) < 1e-9)
        #expect(p.isApproximate("my-custom-model") == false)
        #expect(abs(cost(p, "claude-sonnet-4-5") - 100) < 1e-9)
    }

    @Test func malformedOverridesAreIgnored() throws {
        let (p, dir) = try pricing(overrides: #"{"bad": [1, 2], "worse": "x"}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(p.lookup("bad") == nil)
        #expect(cost(p, "claude-sonnet-4-5") > 0)   // bundled table still loads
    }

    @Test func oneBadOverrideDoesNotHideTheOthers() throws {
        let (p, dir) = try pricing(overrides: #"{"Good": [1, 2, 3, 4], "a": [1, 2, 3], "b": [-1, 0, 0, 0], "c": [true, 0, 0, 0], "d": "x"}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(abs(cost(p, "good") - 1) < 1e-9)
        #expect(p.problems.count == 4 && p.problems.first?.hasPrefix("« a » ignoré") == true)
        for m in ["a", "b", "c", "d"] { #expect(p.lookup(m)?.source != .custom) }

        let url = dir.appendingPathComponent("overrides.json")
        for broken in ["{", "[1]", ""] {
            try Data(broken.utf8).write(to: url)
            p.reload()
            #expect(p.problems.count == 1 && p.lookup("good") == nil && cost(p, "claude-sonnet-4-5") > 0)
        }
        try Data(#"{"good": [5, 0, 0, 0]}"#.utf8).write(to: url)
        p.reload()
        #expect(p.problems.isEmpty && abs(cost(p, "good") - 5) < 1e-9)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        p.reload()
        #expect(p.problems.count == 1 && p.lookup("good") == nil)
        try FileManager.default.removeItem(at: url)
        p.reload()
        #expect(p.problems.isEmpty)
    }

    @Test func familyFallbackIsApproximate() throws {
        let (p, dir) = try pricing(overrides: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        let future = "claude-sonnet-99-preview"
        #expect(cost(p, future) > 0)
        #expect(p.isApproximate(future))
        #expect(!p.isApproximate("claude-sonnet-4-5"))
    }

    @Test func oneHourCacheWritesCostTwiceTheInput() throws {
        let (p, dir) = try pricing(overrides: #"{"mine": [4, 0, 0, 5], "free-writes": [4, 0, 0, 0]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        func cost(_ model: String, write: Int, oneHour: Int) -> Double {
            p.cost(UsageRecord(provider: "t", model: model, project: "", day: "", cacheWrite: write, cacheWrite1h: oneHour))
        }
        let m = 1_000_000
        #expect(abs(cost("mine", write: m, oneHour: 0) - 5) < 1e-9)
        #expect(abs(cost("mine", write: m, oneHour: m) - 8) < 1e-9)
        #expect(abs(cost("mine", write: 2 * m, oneHour: m) - 13) < 1e-9)
        #expect(cost("free-writes", write: m, oneHour: m) == 0)
        let input = p.cost(UsageRecord(provider: "t", model: "claude-sonnet-4-5", project: "", day: "", input: m))
        #expect(abs(cost("claude-sonnet-4-5", write: m, oneHour: m) - 2 * input) < 1e-9)
    }

    @Test func oneHourWritesAreReadSummedAndCountedOnce() throws {
        func line(_ id: String, _ cache: String) -> Substring {
            Substring(#"{"type":"assistant","timestamp":"2026-05-01T10:00:00Z","sessionId":"s","requestId":"r","message":{"id":"\#(id)","model":"claude-sonnet-4-5","usage":{"output_tokens":1,"cache_creation_input_tokens":100\#(cache)}}}"#)
        }
        let es = ClaudeCode.parse(lines: [
            line("mixed", #","cache_creation":{"ephemeral_5m_input_tokens":40,"ephemeral_1h_input_tokens":60}"#),
            line("absent", ""),
            line("too-big", #","cache_creation":{"ephemeral_1h_input_tokens":500}"#),
        ])
        let byKey = Dictionary(uniqueKeysWithValues: es.map { ($0.key, $0) })
        #expect(byKey["mixed|r"]?.cacheWrite1h == 60)
        #expect(byKey["absent|r"]?.cacheWrite == 100 && byKey["absent|r"]?.cacheWrite1h == nil)
        #expect(byKey["too-big|r"]?.cacheWrite1h == 100)

        let (recs, hours) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
        let r = try #require(recs.first)
        #expect(recs.count == 1 && r.cacheWrite == 300 && r.cacheWrite1h == 160 && r.totalTokens == 303)
        let total = Pricing.shared.cost(r)
        #expect(abs(hours.reduce(0) { $0 + $1.cost } - total) < 1e-9)
        #expect(abs((SessionInfo.all(from: es).first?.cost ?? 0) - total) < 1e-9)
    }

    @Test func lookupsAreStable() throws {
        let (p, dir) = try pricing(overrides: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        for m in ["gpt-5", "claude-opus-4-1-20250805", "gemini-2.5-pro", "nope-model"] {
            let a = p.lookup(m), b = p.lookup(m), fresh = Pricing(overridesPath: dir.appendingPathComponent("none").path).lookup(m)
            #expect(a?.price == b?.price && a?.approximate == b?.approximate)
            #expect(a?.price == fresh?.price)   // deterministic across instances
        }
    }
}

// MARK: - Special prices

@Suite struct SpecialPriceTests {
    private let haiku = "claude-haiku-5-5", day = "2026-11-20"

    /// Prices of this test only: 1, 10, 0.1 and 1.25 for every model below.
    private func pricing(overrides: String = "{}") throws -> (Pricing, URL) {
        let dir = try tempDir()
        let f = dir.appendingPathComponent("overrides.json")
        try Data(overrides.utf8).write(to: f)
        let price = Price(input: 1, output: 10, cacheRead: 0.1, cacheWrite: 1.25)
        let keys = Set(SpecialPrice.long.keys).union(SpecialPrice.fast.keys).union(["anthropic/claude-sonnet-4-5"])
        // Newer than the bundled table, which then changes none of these prices.
        var book = PriceBook(day: "2099-01-01")
        for k in keys { book.prices[k] = [DatedPrice(from: "", price: price)] }
        let history = dir.appendingPathComponent("history.json")
        try JSONEncoder().encode(book).write(to: history)
        return (Pricing(overridesPath: f.path, historyPath: history.path), dir)
    }

    private func noon(_ day: String) -> Double { Day.date(day)!.addingTimeInterval(12 * 3600).timeIntervalSince1970 }

    private func entry(_ model: String, input: Int = 0, output: Int = 0, read: Int = 0, write: Int = 0,
                       oneHour: Int? = nil, fast: Bool? = nil, on day: String = "2026-11-20") -> Entry {
        Entry(key: UUID().uuidString, ts: noon(day), model: model, project: "p", input: input, output: output,
              cacheRead: read, cacheWrite: write, session: "s", cacheWrite1h: oneHour,
              prompt: input + read + write, fast: fast)
    }

    /// How many times the usual cost the entry is billed.
    private func times(_ p: Pricing, _ e: Entry, _ provider: String = "claude") -> Double {
        let r = UsageRecord(e, provider: provider)
        var usual = r
        usual.extra = nil
        return p.cost(r) / p.cost(usual)
    }

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    @Test func aLongRequestCostsMoreInFull() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        let short = entry(haiku, input: 10_000, output: 500, read: 60_000, write: 30_000, oneHour: 10_000)
        let long = entry(haiku, input: 10_001, output: 500, read: 60_000, write: 30_000, oneHour: 10_000)
        #expect(near(times(p, short), 1) && UsageRecord(short, provider: "claude").extra == nil)
        #expect(near(times(p, long), 5))
        // Each kind of token on its own, so that one cannot make up for another.
        for e in [entry(haiku, input: 100_001), entry(haiku, read: 100_001), entry(haiku, write: 100_001),
                  entry(haiku, write: 100_001, oneHour: 100_001)] {
            #expect(near(times(p, e), 5))
        }
        // The answer does not count towards the threshold.
        #expect(near(times(p, entry(haiku, input: 1, output: 200_000)), 1))
        for name in ["claude-haiku-5-5-20261001", "Claude-Haiku-5-5"] {
            #expect(near(times(p, entry(name, input: 100_001)), 5), "\(name)")
        }
        #expect(near(times(p, entry("claude-sonnet-4-5", input: 900_000)), 1))
    }

    @Test func shortRequestsNeverAddUpToALongOne() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        let short = (0..<5).map { _ in entry(haiku, input: 80_000, output: 10) }
        let long = entry(haiku, input: 150_000, output: 20)
        func total(_ es: [Entry]) throws -> UsageRecord {
            let (recs, _) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
            #expect(recs.count == 1)
            return try #require(recs.first)
        }
        #expect(try total(short).extra == nil)
        for es in [short + [long], [long] + short] {
            let r = try total(es)
            #expect(near(p.cost(r), (400_000 + 500 + 5 * (150_000 + 200)) / 1e6))
            #expect(r.messages == 6 && r.input == 550_000 && r.output == 70 && r.totalTokens == 550_070)
        }
    }

    @Test func fastModeDoublesOnlyKnownModels() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        func e(_ model: String, _ fast: Bool?) -> Entry {
            entry(model, input: 10, output: 10, read: 10, write: 10, oneHour: 5, fast: fast)
        }
        for m in ["claude-opus-5-5", "claude-opus-5", "claude-fable-5-2", "claude-mythos-5-2"] {
            #expect(near(times(p, e(m, true)), 2), "\(m)")
            #expect(near(times(p, e(m, nil)), 1), "\(m)")
        }
        for m in [haiku, "claude-sonnet-4-5", "claude-opus-5-9"] {
            #expect(UsageRecord(e(m, true), provider: "claude").extra == nil, "\(m)")
        }
    }

    @Test func geminiThresholdAndLastDay() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        for m in ["gemini-3.1-pro-preview", "gemini-3.1-pro-preview-customtools"] {
            #expect(near(times(p, entry(m, input: 50_000, output: 9, read: 150_000), "gemini"), 1), "\(m)")
            #expect(near(times(p, entry(m, input: 50_001, read: 150_000), "gemini"), 2), "\(m)")
            let r = UsageRecord(entry(m, input: 200_001, output: 1_000), provider: "gemini")
            #expect(near(p.cost(r), (2 * 200_001 + 1.5 * 10 * 1_000) / 1e6), "\(m)")
        }
        #expect(near(times(p, entry("gemini-2.5-pro", input: 200_001, on: "2026-11-30"), "gemini"), 2))
        #expect(near(times(p, entry("gemini-2.5-pro", input: 200_001, on: "2026-12-01"), "gemini"), 1))
    }

    private func reroutedPricing(overrides: String = "{}") throws -> (Pricing, URL) {
        let dir = try tempDir()
        let f = dir.appendingPathComponent("overrides.json")
        try Data(overrides.utf8).write(to: f)
        func price(_ v: Double) -> Price { Price(input: v, output: v, cacheRead: v, cacheWrite: v) }
        var book = PriceBook(day: "2099-01-01")
        for (key, to) in SpecialPrice.billedAs {
            book.prices[key] = [DatedPrice(from: "", price: price(10)), DatedPrice(from: "2026-11-10", price: price(12)),
                                DatedPrice(from: "2026-12-20", price: price(99))]
            book.prices[to.key] = [DatedPrice(from: "", price: price(1)), DatedPrice(from: "2026-11-20", price: price(2)),
                                   DatedPrice(from: "2027-01-01", price: price(4))]
        }
        let history = dir.appendingPathComponent("history.json")
        try JSONEncoder().encode(book).write(to: history)
        return (Pricing(overridesPath: f.path, historyPath: history.path), dir)
    }

    @Test(arguments: ["gemini-2.5-pro", "gemini-2.5-flash"])
    func aReroutedModelTakesTheOtherPriceFromItsDay(_ model: String) throws {
        let (p, dir) = try reroutedPricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        let expected = ["2026-11-01": 10.0, "2026-11-30": 12, "2026-12-01": 2, "2026-12-25": 2, "2027-01-01": 4]
        for (day, price) in expected {
            let r = UsageRecord(entry(model, input: 1_000_000, on: day), provider: "other")
            #expect(near(p.cost(r), price), "\(day)")
        }
        let found = try #require(p.lookup(model))
        #expect(found.price.input == 4 && found.key == "google/" + model)
        #expect(found.billedAs == SpecialPrice.billedAs["google/" + model]?.key)
        // A long request before that day is still raised, on the old price.
        if model == "gemini-2.5-pro" {
            let long = UsageRecord(entry(model, input: 1_000_000, on: "2026-11-30"), provider: "gemini")
            #expect(near(p.cost(long), 24))
        }
    }

    @Test func reroutingLeavesOtherPricesAlone() throws {
        let (p, dir) = try reroutedPricing(overrides: #"{"gemini-2.5-pro": [7, 7, 7, 7]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        let own = try #require(p.lookup("gemini-2.5-pro"))
        #expect(own.source == .custom && own.price.input == 7 && own.billedAs == nil)
        // Priced from Gemini 2.5 Flash for lack of a better one: not rerouted itself.
        let similar = try #require(p.lookup("gemini-99-flash-unknown"))
        #expect(similar.approximate && similar.key == "google/gemini-2.5-flash" && similar.billedAs == nil)
        #expect(similar.price.input == 99)
    }

    @Test func aJoinedPriceKeepsTheOldestOne() {
        func at(_ from: String, _ v: Double) -> DatedPrice {
            DatedPrice(from: from, price: Price(input: v, output: v, cacheRead: v, cacheWrite: v))
        }
        // First seen after the change: its own price still applies before.
        #expect(SpecialPrice.join([at("2026-12-05", 9)], [at("", 1)], from: "2026-12-01") == [at("", 9), at("2026-12-01", 1)])
        #expect(SpecialPrice.join([at("", 9)], [], from: "2026-12-01") == [at("", 9)])
    }

    @Test func geminiToolTokensAreNotPartOfThePrompt() throws {
        func parse(_ input: Int) throws -> Entry {
            let json = #"{"sessionId":"s","messages":[{"type":"gemini","id":"a","timestamp":"2026-11-20T12:00:00Z","model":"gemini-3.1-pro-preview","tokens":{"input":\#(input),"cached":150000,"output":5,"thoughts":3,"tool":4000}}]}"#
            let es = try #require(GeminiCLI.parse(data: Data(json.utf8), path: "/u/.gemini/tmp/p/chats/s.json"))
            return try #require(es.first)
        }
        let short = try parse(200_000), long = try parse(200_001)
        #expect(short.prompt == 200_000 && short.input == 54_000)
        #expect(UsageRecord(short, provider: "gemini").extra == nil)
        let x = try #require(UsageRecord(long, provider: "gemini").extra)
        #expect(x == ExtraTokens(input: 54_001, output: 4, cacheRead: 150_000))
    }

    @Test func otherSourcesKeepTheUsualPrice() {
        var e = entry(haiku, input: 500_000, fast: true)
        for provider in ["codex", "cursor", "kiro", "gemini"] {
            #expect(SpecialPrice.extra(e, provider: provider, day: day) == nil, "\(provider)")
        }
        #expect(SpecialPrice.extra(e, provider: "claude", day: day) != nil)
        e.estimated = true
        #expect(SpecialPrice.extra(e, provider: "claude", day: day) == nil)
        // Read by an earlier version: neither the size nor the speed is known.
        e.estimated = false; e.prompt = nil; e.fast = nil
        #expect(SpecialPrice.extra(e, provider: "claude", day: day) == nil)
    }

    @Test func customAndApproximatePricesAreNotRaised() throws {
        let (p, dir) = try pricing(overrides: #"{"claude-haiku-5-5": [3, 0, 0, 0]}"#)
        defer { try? FileManager.default.removeItem(at: dir) }
        let r = UsageRecord(entry(haiku, input: 200_000), provider: "claude")
        #expect(r.extra != nil && near(p.cost(r), 0.6))
        // The same record follows the prices when they change.
        try Data("{}".utf8).write(to: dir.appendingPathComponent("overrides.json"))
        p.reload()
        #expect(near(p.cost(r), 1))

        func result(_ source: PriceSource, approximate: Bool = false, key: String = "anthropic/claude-haiku-5-5") -> PriceResult {
            PriceResult(dated: [DatedPrice(from: "", price: Price(input: 1, output: 1, cacheRead: 1, cacheWrite: 1))],
                        approximate: approximate, source: source, key: key)
        }
        #expect(SpecialPrice.applies(to: result(.modelsDev)))
        #expect(!SpecialPrice.applies(to: result(.modelsDev, approximate: true)))
        #expect(!SpecialPrice.applies(to: result(.builtin)) && !SpecialPrice.applies(to: result(.custom)))
        #expect(!SpecialPrice.applies(to: result(.modelsDev, key: "anthropic/claude-sonnet-4-5")))
    }

    @Test func theExtraUsesThePriceOfItsDay() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let p = Pricing(overridesPath: nil, historyPath: dir.appendingPathComponent("h.json").path)
        func table(_ input: Double) -> PriceDownload.Answer {
            .table(["anthropic/claude-haiku-5-5": Price(input: input, output: 0, cacheRead: 0, cacheWrite: 0)], etag: nil)
        }
        p.apply(table(7), now: Date(timeIntervalSince1970: noon("2099-01-10")))
        p.apply(table(9), now: Date(timeIntervalSince1970: noon("2099-01-20")))
        func cost(_ day: String) -> Double { p.cost(UsageRecord(entry(haiku, input: 200_000, on: day), provider: "claude")) }
        #expect(near(cost("2099-01-15"), 7) && near(cost("2099-01-20"), 9))
    }

    private func line(_ id: String, _ usage: String, output: Int = 1) -> Substring {
        Substring(#"{"type":"assistant","timestamp":"2026-11-20T12:00:00Z","sessionId":"s","requestId":"r","message":{"id":"\#(id)","model":"claude-opus-5-5","usage":{"input_tokens":1,"cache_read_input_tokens":20,"cache_creation_input_tokens":300,"output_tokens":\#(output)\#(usage)}}}"#)
    }

    @Test func claudeLogsGiveTheSizeAndSpeed() {
        let es = ClaudeCode.parse(lines: [
            line("absent", ""), line("null", #","speed":null,"iterations":null"#),
            line("one", #","speed":"standard","iterations":[{"type":"message"}]"#),
            line("several", #","speed":"fast","iterations":[{"type":"compaction"},{"type":"message"}]"#),
        ])
        let byKey = Dictionary(uniqueKeysWithValues: es.map { ($0.key, $0) })
        for id in ["absent", "null", "one"] {
            #expect(byKey[id + "|r"]?.prompt == 321 && byKey[id + "|r"]?.fast == nil, "\(id)")
        }
        #expect(byKey["several|r"]?.prompt == nil && byKey["several|r"]?.fast == true)
    }

    @Test func noCopyOfAMessageLosesItsSpeed() throws {
        let fast = #","speed":"fast""#
        for (a, b) in [(line("m", fast), line("m", "", output: 9)), (line("m", ""), line("m", fast, output: 9)),
                       (line("m", fast, output: 9), line("m", "")), (line("m", "", output: 9), line("m", fast))] {
            for es in [ClaudeCode.parse(lines: [a, b]),
                       ClaudeCode.merge(ClaudeCode.parse(lines: [a]), ClaudeCode.parse(lines: [b]))] {
                #expect(es.count == 1 && es.first?.output == 9 && es.first?.fast == true)
            }
        }
    }

    @Test func theMostDetailedCopyWins() {
        let full = entry("m", input: 5, fast: true)
        var old = full
        old.prompt = nil; old.fast = nil
        #expect(full.supersedes(old) && !old.supersedes(full))
        var sized = old
        sized.prompt = 5
        #expect(sized.supersedes(old) && !old.supersedes(sized))
        #expect(full.supersedes(sized) && !sized.supersedes(full))
        var oneHour = old
        oneHour.cacheWrite1h = 0
        #expect(oneHour.supersedes(full) && !full.supersedes(oneHour))
        var longer = old
        longer.output = 1
        #expect(longer.supersedes(full) && !full.supersedes(longer))
    }

    @Test func entriesSavedByEarlierVersionsAreStillRead() throws {
        let json = #"{"key":"k","ts":0,"model":"m","project":"p","input":1,"output":2,"cacheRead":3,"cacheWrite":4,"estimated":false}"#
        let e = try JSONDecoder().decode(Entry.self, from: Data(json.utf8))
        #expect(e.prompt == nil && e.fast == nil && e.output == 2)
        let new = entry("m", input: 5, fast: true)
        #expect(try JSONDecoder().decode(Entry.self, from: JSONEncoder().encode(new)) == new)
    }

    @Test func totalsHoursAndSessionsAgree() throws {
        let es = [entry(haiku, input: 150_000, output: 100), entry(haiku, input: 50_000, output: 100),
                  entry("claude-opus-5-5", input: 1_000, output: 100, fast: true)]
        let (recs, hours) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
        let total = recs.reduce(0) { $0 + Pricing.shared.cost($1) }
        #expect(recs.contains { $0.extra != nil } && total > 0)
        #expect(near(hours.reduce(0) { $0 + $1.cost }, total))
        #expect(near(SessionInfo.all(from: es).first?.cost ?? 0, total))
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
            Set(c.appendedEntries(for: f.path, parse: ClaudeCode.parse(data:), merge: ClaudeCode.merge).map(\.key))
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
        #expect(c.isDirty)
        #expect(x.open().count == 1)   // the deleted log is still in the cache file
        try FileManager.default.removeItem(at: x.history)
        c.save()
        #expect(!c.isDirty)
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
        #expect(Set(Discovery.providers().filter(\.keepsHistory).map(\.id)) == ["claude", "codex", "gemini"])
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

// MARK: - Filters

@MainActor @Suite struct FilterTests {
    func r(_ day: String, _ model: String, _ key: String, provider: String = "claude") -> UsageRecord {
        var r = UsageRecord(provider: provider, model: model, project: "site", day: day, input: 1)
        r.projectKey = key
        return r
    }

    @Test func everyConditionApplies() {
        let a = r("2026-05-01", "m1", "/a/site"), b = r("2026-05-03", "m2", "/b/site", provider: "codex")
        #expect(UsageFilter().contains(a) && UsageFilter().contains(b))
        #expect(UsageFilter(project: "/a/site").contains(a) && !UsageFilter(project: "/a/site").contains(b))
        #expect(UsageFilter(model: "m2").contains(b) && !UsageFilter(model: "m2").contains(a))
        #expect(!UsageFilter(provider: "codex", model: "m1").contains(a))
        let days = UsageFilter(from: "2026-05-01", to: "2026-05-03")
        #expect(days.contains(a) && days.contains(b))   // both ends included
        #expect(!UsageFilter(from: "2026-05-02").contains(a) && !UsageFilter(to: "2026-05-02").contains(b))
    }

    @Test func periodsGiveDays() throws {
        let now = try #require(Day.date("2026-05-10")), start = try #require(Day.date("2026-04-02"))
        #expect(Period(range: .week).days(now: now) == ("2026-05-04", nil))
        #expect(Period(range: .all).days(now: now) == (nil, nil))
        #expect(Period(range: .custom, from: now, to: start).days() == ("2026-04-02", "2026-05-10"))
    }

    @Test func storeFollowsNewRecords() throws {
        let store = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        store.records = [r("2026-05-01", "m1", "/a/site"), r("2026-05-01", "m1", "/b/site")]
        let f = UsageFilter(project: "/b/site")
        #expect(store.filtered(f).count == 1)
        store.records.append(r("2026-05-02", "m1", "/b/site"))
        #expect(store.filtered(f).count == 2)
    }
}

@MainActor @Suite struct DayPickTests {
    @Test func aDayIsShownAloneThenThePeriodComesBack() throws {
        let a = try #require(Day.date("2026-05-01")), b = try #require(Day.date("2026-05-02"))
        let ui = DashState()
        ui.period.range = .week
        let week = ui.period
        ui.pick(a)
        #expect(ui.period.onlyDay == "2026-05-01" && ui.periodBefore == week)
        ui.pick(b)   // another day keeps the same way back
        #expect(ui.period.onlyDay == "2026-05-02" && ui.periodBefore == week)
        ui.pick(b)
        #expect(ui.period == week && ui.periodBefore == nil)
    }

    @Test func aPeriodChangedByHandIsNotUndone() throws {
        let a = try #require(Day.date("2026-05-01"))
        let ui = DashState()
        ui.period.range = .week
        ui.pick(a)
        ui.period.range = .month
        #expect(ui.periodBefore == nil)
        ui.period.range = .custom   // the same dates again, but picked by hand
        #expect(ui.period.onlyDay == "2026-05-01" && ui.periodBefore == nil)
        ui.pick(a)
        #expect(ui.period.range == .all)
    }
}

@MainActor @Suite struct CompareTests {
    let cal = Calendar.current

    func at(_ day: String, _ hour: Int, _ minute: Int = 0) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(cal.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    func r(_ day: String, _ tokens: Int, provider: String = "claude", model: String = "m", key: String = "/a") -> UsageRecord {
        UsageRecord(provider: provider, model: model, project: "p", day: day, input: tokens, projectKey: key)
    }

    func store(_ records: [UsageRecord], _ hours: [HourBucket] = []) throws -> Store {
        let s = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        s.records = records; s.hours = hours
        return s
    }

    func custom(_ from: String, _ to: String) throws -> Period {
        Period(range: .custom, from: try #require(Day.date(from)), to: try #require(Day.date(to)))
    }

    @Test func eachPeriodHasTheSameLengthBefore() throws {
        let now = try at("2026-05-20", 14, 30)
        func days(_ p: Period) -> [String]? {
            p.previous(now: now).map { [Day.string($0.first), Day.string($0.last), $0.cutoff.map { $0.formatted(.iso8601) } ?? ""] }
        }
        func time(_ day: String) throws -> String { try at(day, 14, 30).formatted(.iso8601) }
        #expect(days(Period(range: .all)) == nil)
        #expect(days(Period(range: .today)) == ["2026-05-19", "2026-05-19", try time("2026-05-19")])
        #expect(days(Period(range: .week)) == ["2026-05-07", "2026-05-13", try time("2026-05-13")])
        #expect(days(Period(range: .month)) == ["2026-03-22", "2026-04-20", try time("2026-04-20")])
        #expect(days(try custom("2026-05-10", "2026-05-12")) == ["2026-05-07", "2026-05-09", ""])
        #expect(days(try custom("2026-05-12", "2026-05-10")) == ["2026-05-07", "2026-05-09", ""])
        #expect(days(try custom("2026-05-20", "2026-05-20")) == days(Period(range: .today)))
        #expect(days(try custom("2026-05-19", "2026-05-25")) == ["2026-05-17", "2026-05-18", try time("2026-05-18")])
        #expect(days(try custom("2026-05-21", "2026-05-22")) == nil)   // not there yet
    }

    /// Across both changes of time of a year, wherever the tests run in Europe or in America.
    @Test func clockChangesDoNotShiftDays() throws {
        let now = try at("2026-12-01", 12)
        for (from, to, first, last) in [("2026-03-07", "2026-04-05", "2026-02-05", "2026-03-06"),
                                        ("2026-10-20", "2026-11-03", "2026-10-05", "2026-10-19")] {
            let p = try #require(try custom(from, to).previous(now: now))
            #expect(Day.string(p.first) == first && Day.string(p.last) == last)
        }
    }

    @Test func aRunningDayStopsTheBaseAtTheSameTime() throws {
        let now = try at("2026-05-20", 14, 30)
        func h(_ hour: Int, _ tokens: Int, model: String = "m", key: String = "/a") throws -> HourBucket {
            HourBucket(provider: "claude", hour: Int(try at("2026-05-19", hour).timeIntervalSince1970 / 3600),
                       tokens: tokens, cost: 0, projectKey: key, model: model)
        }
        let s = try store([r("2026-05-01", 1), r("2026-05-19", 1300), r("2026-05-20", 300), r("2026-05-20", 50, model: "n")],
                          [try h(9, 100), try h(14, 200), try h(20, 1000), try h(9, 25, model: "n"), try h(9, 0, key: "/b")])
        // Only meaningful where hours start on the hour; the share of 14 h still counts for half.
        if cal.timeZone.secondsFromGMT(for: now) % 3600 == 0 {
            #expect(s.changes(Period(range: .today), model: "m", now: now)?.tokens.long == "+50 % par rapport à hier à la même heure")
            #expect(s.changes(Period(range: .today), model: "n", now: now)?.tokens.long.hasPrefix("+100 %") == true)
            #expect(s.changes(Period(range: .today), project: "/a", now: now)?.tokens.long.hasPrefix("+56 %") == true)
        }
        #expect(s.changes(Period(range: .all), now: now) == nil)
    }

    @Test func wholeAndRunningDaysAddUp() throws {
        let now = try at("2026-05-20", 12)
        let hour = Int(try at("2026-05-13", 8).timeIntervalSince1970 / 3600)
        let s = try store([r("2026-05-01", 1), r("2026-05-08", 60), r("2026-05-13", 900), r("2026-05-18", 50)],
                          [HourBucket(provider: "claude", hour: hour, tokens: 40, cost: 0, projectKey: "/a", model: "m")])
        #expect(s.changes(Period(range: .week), now: now)?.tokens.long == "−50 % par rapport aux 7 jours précédents")
    }

    @Test func filtersApplyToBothSides() throws {
        let now = try at("2026-05-20", 12)
        let s = try store([r("2026-05-01", 1), r("2026-05-01", 1, provider: "codex"),
                           r("2026-05-09", 100), r("2026-05-09", 900, provider: "codex"), r("2026-05-09", 10, key: "/b"),
                           r("2026-05-10", 120), r("2026-05-10", 30, key: "/b")])
        let day = try custom("2026-05-10", "2026-05-10")
        #expect(s.changes(day, provider: "claude", project: "/a", now: now)?.tokens.long == "+20 % par rapport à la veille")
        #expect(s.changes(day, project: "/b", now: now)?.tokens.long.hasPrefix("+200 %") == true)
        #expect(s.changes(day, provider: "codex", now: now)?.tokens.long.hasPrefix("−100 %") == true)
    }

    @Test func aShortHistoryIsNotCompared() throws {
        let now = try at("2026-05-20", 12), day = try custom("2026-05-10", "2026-05-11")
        func long(_ rs: [UsageRecord]) throws -> String? { try store(rs).changes(day, now: now)?.tokens.long }
        let short = "historique trop court pour comparer"
        #expect(try long([r("2026-05-09", 10), r("2026-05-10", 10)]) == short)
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10)])?.hasPrefix("0 %") == true)
        // One agent known long enough does not make up for another.
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-10", 5, provider: "codex")]) == short)
        let mixed = try store([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-10", 5, provider: "codex")])
        let help = try #require(mixed.changes(day, now: now)?.cost.help)
        #expect(help.contains(": codex.") && !help.contains("claude"))
        #expect(mixed.changes(day, provider: "claude", now: now)?.tokens.long.hasPrefix("0 %") == true)
        // An agent not used in either period does not matter.
        #expect(try long([r("2026-05-08", 10), r("2026-05-10", 10), r("2026-05-19", 5, provider: "codex")])?.hasPrefix("0 %") == true)
        #expect(try long([r("2026-05-01", 10), r("2026-05-10", 10)]) == "rien les 2 jours précédents")
        #expect(try long([r("2026-05-01", 10)]) == "")
    }

    @Test func amountsStayReadable() {
        #expect(ChangeText.amount(112, 100) == "+12 %" && ChangeText.amount(88, 100) == "−12 %")
        #expect(ChangeText.amount(99.8, 100) == "0 %" && ChangeText.amount(0, 100) == "−100 %")
        #expect(ChangeText.amount(1400, 100) == "×14")
    }

    @Test func hoursKeepTheirModel() {
        func e(_ key: String, _ model: String) -> Entry { Entry(key: key, ts: 3600, model: model, project: "p", input: 5, output: 0, cacheRead: 0, cacheWrite: 0) }
        let (_, hours) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: [e("1", "a"), e("2", "b"), e("3", "b")]))])
        #expect(Dictionary(hours.map { ($0.model, $0.tokens) }, uniquingKeysWith: +) == ["a": 5, "b": 10])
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

@Suite struct SessionListTests {
    @Test func sessionsTouchingThePeriodAreKept() throws {
        func s(_ id: String, _ start: String, _ last: String, _ key: String) throws -> SessionInfo {
            SessionInfo(id: id, projectKey: key, project: "p", model: "m", start: try #require(Day.date(start)),
                        last: try #require(Day.date(last)).addingTimeInterval(86_399), messages: 1, tokens: 1, cost: 1, active: 0)
        }
        let list = [try s("new", "2026-05-06", "2026-05-06", "/a"), try s("over", "2026-05-01", "2026-05-03", "/a"),
                    try s("old", "2026-05-01", "2026-05-01", "/b")]
        func ids(_ f: UsageFilter) -> [String] { SessionInfo.matching(list, f).map(\.id) }
        #expect(ids(UsageFilter()) == ["new", "over", "old"])
        #expect(ids(UsageFilter(from: "2026-05-03")) == ["new", "over"])
        #expect(ids(UsageFilter(from: "2026-05-02", to: "2026-05-05")) == ["over"])
        #expect(ids(UsageFilter(to: "2026-05-01")) == ["over", "old"])
        #expect(ids(UsageFilter(model: "other", project: "/b")) == ["old"])
    }

    func s(_ id: String, _ project: String, _ model: String = "claude-opus-4-5", last: Double = 0, tokens: Int = 0,
           cost: Double = 0, active: Double = 0) -> SessionInfo {
        SessionInfo(id: id, projectKey: project, project: project, model: model, start: Date(timeIntervalSince1970: 0),
                    last: Date(timeIntervalSince1970: last), messages: 1, tokens: tokens, cost: cost, active: active)
    }

    @Test func sessionsAreSortedThenTheMostRecentFirst() {
        let list = [s("a", "p", last: 1, tokens: 5, cost: 2, active: 60), s("b", "p", last: 2, tokens: 9, cost: 2, active: 30),
                    s("c", "p", last: 3, tokens: 1, cost: 7, active: 60), s("d", "p", last: 3, tokens: 1, cost: 1, active: 10)]
        func ids(_ sort: SessionSort) -> String { sort.sorted(list).map(\.id).joined() }
        #expect(ids(.recent) == "dcba")
        #expect(ids(.cost) == "cbad")
        #expect(ids(.active) == "cabd")
        #expect(ids(.tokens) == "badc")
    }

    @Test func everyWordIsSearchedInTheProjectOrTheModel() {
        let list = [s("a", "Café"), s("b", "cafe-api", "claude-sonnet-4-5"), s("c", "")]
        func ids(_ query: String) -> String { SessionInfo.search(list, query).map(\.id).joined() }
        #expect(ids("") == "abc" && ids("  ") == "abc")
        #expect(ids("CAFE") == "ab")
        #expect(ids(" sonnet  café ") == "b")   // one word in the model, the other in the project
        #expect(ids("sans projet") == "c")
        #expect(ids("café rien").isEmpty)
    }

    @Test func anotherOrderOrSearchShowsTheFirstRowsAgain() {
        let list = SessionListState()
        list.count = 45
        list.sort = .cost
        #expect(list.count == ListLength.start)
        list.count = 45
        list.query = " "
        #expect(list.count == ListLength.start && !list.isSearching)
        list.count = 45
        list.query = " "   // same text: a field can write it again
        #expect(list.count == 45)
    }
}

// MARK: - Last 7 days

@MainActor @Suite struct WeekTests {
    func store(_ records: [UsageRecord]) throws -> Store {
        let s = Store(disk: QuotaDisk(url: try tempDir().appendingPathComponent("q.json")), start: false)
        s.records = records
        return s
    }

    func r(_ day: String, _ tokens: Int, provider: String = "claude") -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-sonnet-4-5", project: "p", day: day, input: tokens, projectKey: "/a")
    }

    @Test func eachOfTheSevenDaysHasItsSpend() throws {
        // A change of time falls within these days, in Europe and in America.
        for (today, before, first) in [("2026-03-30", "2026-03-23", "2026-03-24"), ("2026-11-02", "2026-10-26", "2026-10-27"),
                                       ("2026-03-10", "2026-03-03", "2026-03-04")] {
            let start = try #require(Day.date(today))
            let now = try #require(Calendar.current.date(bySettingHour: 23, minute: 30, second: 0, of: start))
            let records = [r(before, 9_000_000), r(first, 1_000_000), r(today, 1_000_000), r(today, 2_000_000, provider: "codex"),
                           r("2027-01-01", 5_000_000)]
            let s = try store(records)
            let week = s.week(now: now)
            try #require(week.count == 7)
            #expect(Set(week.map { Day.string($0.date) }).count == 7)
            #expect(Day.string(week[0].date) == first && Day.string(week[6].date) == today)
            #expect(week[0].cost == s.cost(records[1]) && s.cost(records[1]) > 0)
            #expect(abs(week[6].cost - s.cost(records[2]) - s.cost(records[3])) < 0.0001)
            #expect(week.dropFirst().dropLast().allSatisfy { $0.cost == 0 })
        }
    }

    @Test func noUsageGivesSevenEmptyDays() throws {
        #expect(try store([]).week().map(\.cost) == Array(repeating: 0, count: 7))
    }

    @Test func barsFollowTheSpend() {
        #expect(WeekChart.barHeight(10, top: 10) == WeekChart.height)
        #expect(WeekChart.barHeight(5, top: 10) == WeekChart.height / 2)
        #expect(WeekChart.barHeight(0.001, top: 10) == 2)
        #expect(WeekChart.barHeight(0, top: 0) == 0)
    }
}

// MARK: - Page and period kept

/// Preferences kept in memory: the tests write nothing to the Mac.
final class MemoryDefaults: UserDefaults {
    var values: [String: Any] = [:]
    var writes = 0
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value; writes += 1 }
}

@MainActor @Suite struct SavedViewTests {
    func memory() throws -> MemoryDefaults { try #require(MemoryDefaults(suiteName: "ember-tests-memory")) }

    @Test func thePageAndThePeriodComeBackWithoutTheFilters() throws {
        let d = try memory()
        let ui = DashState(defaults: d)
        #expect(ui.sel == "overview" && ui.period.range == .all && d.writes == 0)
        ui.sel = "claude"; ui.period.range = .week; ui.model = "m"; ui.project = "/a"
        #expect(d.writes == 2)
        ui.sel = "claude"
        #expect(d.writes == 2)   // nothing new to write
        let again = DashState(defaults: d)
        #expect(again.sel == "claude" && again.period.range == .week && !again.isFiltered)
        #expect(d.writes == 2)   // reading writes nothing back
        for range in Range.allCases {
            ui.period.range = range
            #expect(DashState(defaults: d).period.range == range)
        }
    }

    @Test func theDatesComeBack() throws {
        let d = try memory()
        let a = try #require(Day.date("2026-05-09")), b = try #require(Day.date("2026-05-02"))
        DashState(defaults: d).period = Period(range: .custom, from: a, to: b)
        let days = DashState(defaults: d).period.days()
        #expect(days.from == "2026-05-02" && days.to == "2026-05-09")
    }

    @Test func aDayPickedInTheCalendarIsNotKept() throws {
        let d = try memory()
        let ui = DashState(defaults: d)
        ui.period.range = .week
        let a = try #require(Day.date("2026-05-01")), b = try #require(Day.date("2026-05-02"))
        ui.pick(a)
        ui.pick(b)
        ui.sel = "codex"
        #expect(DashState(defaults: d).period.range == .week && DashState(defaults: d).sel == "codex")
        ui.period.range = .month   // picked by hand from there
        #expect(DashState(defaults: d).period.range == .month)
        // The same day chosen with the date fields is kept.
        ui.period = Period(range: .custom, from: a, to: a)
        #expect(DashState(defaults: d).period.onlyDay == "2026-05-01")
    }

    @Test func badOrFutureValuesAreReplaced() throws {
        let d = try memory()
        d.values[SavedView.key] = Data("{".utf8)
        #expect(DashState(defaults: d).sel == "overview" && DashState(defaults: d).period.range == .all)
        var v = SavedView(page: nil, period: Period())
        #expect(v.page == "overview" && v.from == nil)
        v.range = "7 jours"
        #expect(v.period().range == .all)
        v.range = "custom"; v.from = "2026-05-01"
        #expect(v.period().range == .all)   // the end is missing
        v.to = "2026-06-01"
        let now = try #require(Day.date("2026-05-10"))
        let days = v.period(now: now).days()
        #expect(days.from == "2026-05-01" && days.to == "2026-05-10")
    }

    @Test func aPageWithNothingToShowGivesTheOverview() {
        func p(_ id: String, _ status: ProviderStatus) -> ProviderInfo {
            ProviderInfo(id: id, name: id, symbol: "x", status: status, paths: [])
        }
        let list = [p("claude", .active(records: 3)), p("cursor", .detectedNoData(reason: "")), p("kiro", .notInstalled)]
        func page(_ asked: String?, quotas: Set<String> = [], hidden: Set<String> = [], loaded: Bool = true) -> String {
            SavedView.page(asked, providers: list, quotas: quotas, hidden: hidden, loaded: loaded)
        }
        for id in ["overview", "sources", "claude", "cursor"] { #expect(page(id) == id) }
        #expect(page(nil) == "overview" && page("inconnu") == "overview" && page("inconnu", loaded: false) == "overview")
        #expect(page("claude", hidden: ["claude"]) == "overview")
        #expect(page("kiro") == "overview" && page("kiro", quotas: ["kiro"]) == "kiro")
        #expect(page("kiro", loaded: false) == "kiro")   // it may still have past usage
    }
}

// MARK: - Aggregates

@Suite struct BreakdownTests {
    @Test func groupsSumsAndSorts() {
        func r(_ m: String, _ p: String, _ n: Int) -> UsageRecord {
            UsageRecord(provider: "x", model: m, project: p, day: "2026-05-01", input: n)
        }
        let rs = [r("a", "p1", 10), r("b", "p1", 30), r("a", "p2", 25), r("c", "p3", 5), r("d", "p3", 5)]
        let byModel = Store.breakdown(rs, by: \.model) { Double($0.input) }
        #expect(byModel.map(\.name) == ["a", "b", "c", "d"])   // ties broken by name
        #expect(byModel[0].cost == 35 && byModel[0].tokens == 35)
        let byProject = Store.breakdown(rs, by: \.project) { Double($0.input) }
        #expect(byProject.map(\.name) == ["p1", "p2", "p3"])
        #expect(Store.breakdown([], by: \.model) { _ in 1 }.isEmpty)
    }

    @Test func emptyGroupsAreLeftOutUnlessAlone() {
        func r(_ m: String, _ n: Int) -> UsageRecord {
            UsageRecord(provider: "x", model: m, project: "", day: "2026-05-01", input: n)
        }
        // A free model with tokens stays, a model without any usage goes.
        #expect(Store.breakdown([r("vide", 0), r("gratuit", 5)], by: \.model) { _ in 0 }.map(\.name) == ["gratuit"])
        #expect(Store.breakdown([r("kiro", 0)], by: \.model) { _ in 0 }.map(\.name) == ["kiro"])
    }

    @Test func barsStackInLegendOrder() {
        func p(_ t: Double, _ s: String) -> SpendChart.Pt { .init(date: Date(timeIntervalSince1970: t), source: s, cost: 1) }
        let want = [p(1, "b"), p(1, "a"), p(1, "Autres"), p(2, "b"), p(2, "a")]
        #expect(SpendChart.ordered(want.reversed(), by: ["b", "a", "Autres"]) == want)
    }

    @Test func calendarFindsTheDayUnderThePointer() {
        func at(_ x: CGFloat, _ y: CGFloat) -> Int? { SpendHeatmap.index(at: CGPoint(x: x, y: y), cols: 10, count: 66) }
        // Squares are 16 points apart, below 18 points for the months.
        #expect(at(0, 18) == 0)
        #expect(at(5, 18 + 16) == 1)
        #expect(at(16, 18) == 7)
        #expect(at(15, 18 + 15) == 0)                  // the gap belongs to the square before it
        #expect(at(9 * 16, 18 + 2 * 16) == 65)         // today
        #expect(at(9 * 16, 18 + 3 * 16) == nil)        // tomorrow
        #expect(at(5, 17) == nil)                      // the months
        #expect(at(-1, 20) == nil)
        #expect(at(10 * 16, 20) == nil)
        #expect(at(5, 18 + 7 * 16) == nil)
    }

    @Test func calendarKeysStayOnDaysThatExist() {
        func move(_ i: Int, _ step: Int) -> Int { SpendHeatmap.move(i, by: step, count: 66) }
        #expect(move(10, 1) == 11 && move(10, -1) == 9)
        #expect(move(10, 7) == 17 && move(10, -7) == 3)
        #expect(move(0, -1) == 0 && move(6, -7) == 6)      // the oldest week
        #expect(move(65, 1) == 65 && move(59, 7) == 59)    // today, and a week that has not come
        #expect(move(58, 7) == 65)
    }

    @Test func calendarSpeaksWhatItShows() throws {
        let date = try #require(Day.date("2026-05-20")), name = SpendHeatmap.dayName(date)
        func spoken(_ rows: [(name: String, cost: Double)], alone: Bool = false) -> String {
            SpendHeatmap.spoken(date, rows: rows, alone: alone)
        }
        #expect(spoken([]) == name + ". Dépense : $0.00")
        #expect(spoken([("a", 2), ("b", 3)]) == name + ". Total : $5.00. b : $3.00. a : $2.00")
        #expect(spoken([("a", 2)], alone: true) == name + ". a : $2.00. Seul jour affiché")
    }

    @Test func calendarDetailsAddUpToTheTotal() {
        func lines(_ r: [(name: String, cost: Double)]) -> [String] { SpendHeatmap.tipLines(r).map { "\($0.0)=\($0.1)" } }
        #expect(lines([]) == ["Dépense=0.0"])
        #expect(lines([("a", 2)]) == ["a=2.0"])
        #expect(lines([("a", 2), ("b", 3)]) == ["Total=5.0", "b=3.0", "a=2.0"])
        // "Autres" never stands for a single line.
        #expect(lines([("a", 1), ("b", 2), ("c", 3), ("d", 4), ("e", 5)]) == ["Total=15.0", "e=5.0", "d=4.0", "c=3.0", "b=2.0", "a=1.0"])
        #expect(lines([("a", 1), ("b", 2), ("c", 3), ("d", 4), ("e", 5), ("f", 6)])
                == ["Total=21.0", "f=6.0", "e=5.0", "d=4.0", "c=3.0", "Autres=3.0"])
    }

    @Test func projectionCountsTheHoursElapsedToday() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "UTC"))
        func project(_ day: Int, _ hour: Int) throws -> Double {
            let now = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour)))
            return Store.projection(30, now: now, calendar: cal)
        }
        #expect(try project(1, 2) == 900)          // the first day counts as a full one
        #expect(try project(2, 12) == 600)         // 1.5 days out of 30
        #expect(try project(16, 0) == 60)
        #expect(try project(30, 23) > 30)
    }

    @Test func decimalsAreFrench() {
        #expect(decimal(1.84) == "1,8")
        #expect(decimal(-37) == "−37,0")
        #expect(decimal(3.2, signed: true) == "+3,2")
        #expect(decimal(-0.01) == "0,0")
        #expect(compact(1_250_000_000) == "1,3G")
        #expect(shareText(0.018) == "1,8 %")
    }
}

// MARK: - Live Claude quota, through Claude Code

@Suite struct LiveClaudeTests {
    func parse(_ json: String) throws -> Result<[QuotaWindow], LiveError> {
        LiveClaude.parse(try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
    }

    @Test func parsesBothWindows() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":[],"seven_day_opus":null,
         "five_hour":{"utilization":44,"resets_at":"2026-12-01T01:20:00.123456+00:00"},
         "seven_day":{"utilization":57.5,"resets_at":"2026-12-03T08:00:00Z"}}}
        """#).get()
        #expect(q.map(\.label) == ["5 h", "7 j"])
        #expect(q.map(\.usedPercent) == [44, 57.5])
        #expect(q.allSatisfy { $0.provider == "claude" && $0.resetsAt != nil })
        let reset = try #require(q[0].resetsAt)
        #expect(abs(reset.timeIntervalSince(try #require(Day.parse("2026-12-01T01:20:00Z")))) < 1)
    }

    @Test func windowsMayBeEmpty() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":null,"five_hour":null,
         "seven_day":{"utilization":10,"resets_at":null}}}
        """#).get()
        #expect(q.count == 1 && q[0].label == "7 j" && q[0].resetsAt == nil)
        #expect(try parse(#"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":null}}}"#).get().isEmpty)
    }

    @Test func readsTheLimitsOfEachModel() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":[],
         "five_hour":{"utilization":10,"resets_at":null},"seven_day":{"utilization":20,"resets_at":null},
         "seven_day_opus":{"utilization":30,"resets_at":"2026-12-03T08:00:00Z"},"seven_day_sonnet":"odd",
         "model_scoped":[{"display_name":"Fable","utilization":40,"resets_at":null},{"display_name":"Opus","utilization":31},
                         {"display_name":"a|b@c","utilization":5},{"display_name":"Bad","utilization":"x"},{"utilization":3},
                         {"display_name":"|@","utilization":1}]}}
        """#).get()
        // Opus is read once; what cannot be read is left out without losing the rest.
        #expect(q.map(\.label) == ["5 h", "7 j", "7 j Opus", "7 j Fable", "7 j abc"])
        #expect(q.map(\.usedPercent) == [10, 20, 30, 40, 5])
        #expect(q[2].resetsAt != nil)
        #expect(q.map(\.title) == ["Session 5 h", "Hebdomadaire", "Hebdomadaire · Opus", "Hebdomadaire · Fable", "Hebdomadaire · abc"])
        #expect(q.map(\.windowMinutes) == [300, 10_080, 10_080, 10_080, 10_080])
        #expect(q.map(\.scope) == [nil, nil, "Opus", "Fable", "abc"])
        #expect(primaryQuota(q)?.label == "7 j")
        #expect(primaryQuota(Array(q.reversed().dropLast(2)) + [q[0]])?.label == "5 h")  // a model's limit is never the main one
        #expect(LiveClaude.scopeName("  Opus   4  ") == "Opus 4")
    }

    /// Anything unclear must be an error, never a made-up level.
    @Test func refusesWhatIsNotAFreshReading() throws {
        #expect(try parse(#"{"rate_limits_available":false,"rate_limits":null}"#).problem?.kind == .unavailable)
        for bad in [
            #"{"rate_limits_available":true,"rate_limits":null}"#,
            #"{"rate_limits_available":true}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[]}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":"44"}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":"44"}}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":44,"resets_at":"soon"}}}"#,
            // Cached level (up to 1 h old): no `limits`, even if `model_scoped` is there.
            #"{"rate_limits_available":true,"rate_limits":{"model_scoped":[],"five_hour":{"utilization":44,"resets_at":null}}}"#,
            "{}",
        ] {
            #expect(try parse(bad).problem?.kind == .failed, "\(bad)")
        }
    }

    @Test func readsOnlyControlResponses() {
        func response(_ s: String) -> (id: String, answer: Result<[String: Any], LiveError>)? { LiveClaude.response(in: Data(s.utf8)) }
        #expect(response("not json") == nil)
        #expect(response(#"{"type":"system","subtype":"init"}"#) == nil)
        let ok = response(#"{"type":"control_response","response":{"subtype":"success","request_id":"usage","response":{"a":1}}}"#)
        #expect(ok?.id == "usage" && ok?.answer.problem == nil)
        let refused = response(#"{"type":"control_response","response":{"subtype":"error","request_id":"usage","error":"unknown"}}"#)
        #expect(refused?.answer.problem?.kind == .failed)
    }

    @Test func repeatedFailuresAreSpacedOut() {
        #expect([0, 1, 2, 3, 4, 50].map { LiveClaude.delay(failures: $0) } == [240, 240, 480, 960, 1800, 1800])
    }

    // MARK: finding and starting Claude Code

    /// Writes an executable script and returns its path.
    func fake(_ body: String, at url: URL, date: Date = Date()) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755, .modificationDate: date], ofItemAtPath: url.path)
        return url.path
    }

    @Test func picksTheNewestInstall() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ClaudeCLI.locate(home: dir.path, systemDirs: []) == nil)
        func bin(_ p: String) -> URL { dir.appendingPathComponent(p + "/claude") }
        _ = try fake("", at: bin(".local/bin"), date: Date(timeIntervalSince1970: 1_000))
        _ = try fake("", at: bin(".nvm/versions/node/v24.1.0/bin"), date: Date(timeIntervalSince1970: 2_000))
        // The date that counts is the one of the real file behind a link.
        let real = try fake("", at: dir.appendingPathComponent("lib/real"), date: Date(timeIntervalSince1970: 3_000))
        let link = bin(".nvm/versions/node/v9.0.0/bin")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real)
        // Not executable: ignored, however recent.
        let plain = try fake("", at: bin(".bun/bin"))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain)
        #expect(ClaudeCLI.locate(home: dir.path, systemDirs: []) == link.path)
    }

    @Test func environmentIsMinimal() {
        let env = ClaudeCLI.environment(for: "/x/bin/claude")
        #expect(Set(env.keys).isSubset(of: ["HOME", "USER", "LOGNAME", "PATH", "DISABLE_AUTOUPDATER", "TMPDIR"]))
        #expect(env["PATH"]?.hasPrefix("/x/bin:") == true)
    }

    @Test func asksAndIgnoresOtherLines() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Answers each request only once it has been received, then notes that its input was closed.
        let path = try fake(#"""
        read -r a; case "$a" in *initialize*) ;; *) exit 1;; esac
        echo 'noise'; echo '{"type":"system"}'
        echo '{"type":"control_response","response":{"subtype":"success","request_id":"init","response":{}}}'
        read -r b; case "$b" in *get_usage*) ;; *) exit 1;; esac
        printf '{"type":"control_response","response":{"subtype":"success",'
        sleep 0.2
        echo '"request_id":"usage","response":{"ok":true}}}'
        read -r c || echo closed > ended
        """#, at: dir.appendingPathComponent("claude"))
        let answer = try LiveClaude.ask(path, cwd: dir.path, timeout: 10, exitGrace: 5).get()
        #expect(answer["ok"] as? Bool == true)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("ended").path))
    }

    @Test func survivesAnEarlyExit() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = try fake("exit 1", at: dir.appendingPathComponent("claude"))
        for _ in 0..<5 { #expect(LiveClaude.ask(path, cwd: dir.path, timeout: 5, exitGrace: 1).problem?.kind == .failed) }
        #expect(LiveClaude.ask(dir.path + "/missing", cwd: dir.path).problem?.kind == .failed)
    }

    @Test func givesUpOnASilentProcess() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Ignores the end of its input and SIGTERM: only SIGKILL stops it.
        let path = try fake("echo $$ > pid; trap '' TERM; while :; do sleep 0.1; done", at: dir.appendingPathComponent("claude"))
        let start = ContinuousClock.now
        #expect(LiveClaude.ask(path, cwd: dir.path, timeout: 1.5, exitGrace: 0.3).problem?.kind == .failed)
        let took = start.duration(to: .now)
        #expect(took > .seconds(1.4) && took < .seconds(6))
        let pid = try #require(Int32(try String(contentsOf: dir.appendingPathComponent("pid"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        Thread.sleep(forTimeInterval: 0.5)
        #expect(kill(pid, 0) == -1)
    }

    @Test func terminalScriptQuotesThePath() {
        #expect(ClaudeLink.script(login: true, path: nil).hasSuffix("\nclaude /login\n"))
        let s = ClaudeLink.script(login: false, path: "/Users/l'ami $x/bin/claude")
        #expect(s.contains(#"export PATH='/Users/l'\''ami $x/bin':"$PATH""#))
        #expect(s.hasSuffix(#"'/Users/l'\''ami $x/bin/claude'"# + "\n"))
    }
}

@Suite struct MenuBarTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    /// `left`: hours before the reset. `age`: seconds since the last reading.
    private func info(_ label: String, used: Double, left: Double = 2, age: Double = 60) -> QuotaInfo {
        let reset = now.addingTimeInterval(left * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"),
                         samples: [QuotaSample(provider: "claude", label: label, t: now.timeIntervalSince1970 - age, used: used,
                                               resets: reset.timeIntervalSince1970, src: "live")], now: now)
    }

    private func make(_ infos: [QuotaInfo], mode: String = "auto", tint: Bool = true, gauge: Bool = true) -> MenuBarState {
        .make(mode: mode, tint: tint, gauge: gauge, provider: "Claude Code", infos: infos, cost: "$4")
    }

    @Test func textColorAndGaugeFollowTheMostCriticalWindow() {
        let session = make([info("5 h", used: 96), info("7 j", used: 40)])
        #expect(session.text == "5 h · 4 %" && session.level == 2 && session.step == 1 && !session.dimmed)
        #expect(session.description == "Ember, Claude Code, Session 5 h : 4 % de quota restant")
        let week = make([info("5 h", used: 10), info("7 j", used: 85)])
        #expect(week.text == "7 j · 15 %" && week.level == 1 && week.step == 3)
        #expect(make([info("7 j", used: 40)]).text == "7 j · 60 %")
    }

    @Test func shortestWindowWinsTies() {
        for infos in [[info("5 h", used: 50), info("7 j", used: 50)], [info("7 j", used: 50), info("5 h", used: 50)]] {
            #expect(MenuBarState.tightest(infos)?.q.label == "5 h")
        }
        // Above the limit is still 0 % left.
        #expect(MenuBarState.tightest([info("7 j", used: 104), info("5 h", used: 100)])?.q.label == "5 h")
    }

    @Test func endedWindowsAreIgnored() {
        #expect(make([info("5 h", used: 100, left: 0), info("7 j", used: 40)]).text == "7 j · 60 %")
        #expect(make([info("5 h", used: 100, left: -1)]) == MenuBarState(text: "$4"))
    }

    @Test func oldReadingIsMarkedButStillCounts() {
        let old = make([info("5 h", used: 90, age: 1801), info("7 j", used: 40)])
        #expect(old.text == "5 h · 10 % ?" && old.level == 1 && old.dimmed)
        #expect(old.description.contains("10 % de quota restant, relevé du "))
        // A plain icon says nothing about the quota: nothing to fade.
        #expect(!make([info("5 h", used: 90, age: 1801)], tint: false, gauge: false).dimmed)
        #expect(!make([info("5 h", used: 90, age: 1800)]).dimmed)
    }

    @Test func modes() {
        let infos = [info("5 h", used: 90)]
        #expect(make(infos, mode: "quota").text == "5 h · 10 %")
        #expect(make(infos, mode: "cost").text == "$4")
        #expect(make(infos, mode: "icon").text == "")
        #expect(make(infos, mode: "icon").level == 1)
        #expect(make([], mode: "auto") == MenuBarState(text: "$4"))
        #expect(make([], mode: "quota") == MenuBarState(text: "—"))
        let plain = make(infos, tint: false, gauge: false)
        #expect(plain.level == nil && plain.step == nil && plain.gauge == nil)
    }

    /// VoiceOver must get the new percentage even when neither the icon nor the text changes.
    @Test func descriptionChangesOnItsOwn() {
        let a = make([info("5 h", used: 50)], mode: "icon"), b = make([info("5 h", used: 51)], mode: "icon")
        #expect(a.text == b.text && a.level == b.level && a.step == b.step)
        #expect(a != b && a.description != b.description)
    }

    @Test func nextChangeIsTheFirstUpcomingOne() {
        let i = info("5 h", used: 50, left: 2, age: 600)
        #expect(i.staleAt == now.addingTimeInterval(1200))
        #expect(QuotaMath.nextChange([i], estimate: nil, now: now) == i.staleAt)
        // Already old: only the end of the window is left.
        #expect(QuotaMath.nextChange([info("5 h", used: 50, age: 4000)], estimate: nil, now: now) == now.addingTimeInterval(7200))
        let estimate = SessionEstimate(used: 10, resetsAt: now.addingTimeInterval(300))
        #expect(QuotaMath.nextChange([i], estimate: estimate, now: now) == estimate.resetsAt)
        #expect(QuotaMath.nextChange([], estimate: nil, now: now) == nil)
        var log = i.q
        log.source = "journal local"
        #expect(QuotaInfo(q: log, samples: i.samples, now: now).staleAt == nil)
    }
}

@Suite struct QuotaAlertTests {
    /// On a minute boundary: one second earlier is another minute.
    private let reset = 1_000_020.0
    private var now: Date { Date(timeIntervalSince1970: reset - 3600) }

    private func window(_ used: Double, reset: Double? = nil, label: String = "5 h", provider: String = "claude") -> QuotaWindow {
        QuotaWindow(provider: provider, label: label, usedPercent: used,
                    resetsAt: Date(timeIntervalSince1970: reset ?? self.reset), source: "live")
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], threshold: Int = 20, full: Bool = true,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        due(quotas, sent: sent, .init(threshold: threshold, full: full), now: now)
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], _ wanted: QuotaAlert.Wanted,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        let now = now ?? self.now
        return QuotaAlert.due(quotas.map { QuotaInfo(q: $0, samples: [], now: now) }, sent: sent, wanted: wanted, now: now)
    }

    @Test func aQuotaIsBackAfterItsLimitOnly() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        #expect(due([window(99)], back).sent.isEmpty)
        let blocked = due([window(100)], back)
        #expect(blocked.alerts.isEmpty && blocked.sent == ["claude|5 h@16667?"])
        // Still blocked, a moving reset time, rounding, or a reading missing before the reset.
        for q in [[window(100)], [window(100, reset: reset + 61)], [window(98)], []] {
            let r = due(q, sent: blocked.sent, back)
            #expect(r.alerts.isEmpty && r.sent == blocked.sent)
        }
        // At the reset, with or without a new window, or earlier if the provider gives it back.
        for (q, t) in [([], later), ([window(3, reset: reset + 18_000)], later), ([window(0)], now)] {
            let r = due(q, sent: blocked.sent, back, now: t)
            #expect(r.alerts.map(\.kind) == [.back] && r.alerts.first?.q.provider == "claude" && r.alerts.first?.q.label == "5 h")
            #expect(r.sent == blocked.sent)  // until macOS takes it
        }
        // Much later than the reset, but still within the delay.
        #expect(due([], sent: blocked.sent, back, now: later.addingTimeInterval(QuotaAlert.backFor - 60)).alerts.count == 1)
        for (wanted, t) in [(back, later.addingTimeInterval(QuotaAlert.backFor)), (QuotaAlert.Wanted(full: true), now)] {
            let r = due([], sent: blocked.sent, wanted, now: t)
            #expect(r.alerts.isEmpty && r.sent.isEmpty)
        }
    }

    @Test func aQuotaIsNotBackWhileAnotherWindowBlocks() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        let week = window(100, reset: reset + 86_400, label: "7 j")
        let sent = due([window(100), week, window(100, provider: "codex")], back).sent
        #expect(sent.count == 3)
        let r = due([week], sent: sent, back, now: later)
        #expect(r.alerts.map(\.q.provider) == ["codex"])
        #expect(r.sent == ["claude|7 j@18107?", "codex|5 h@16667?"])
        // Both end together: one notification.
        let both = due([window(100), window(100, label: "7 j")], back).sent
        let one = due([], sent: both, back, now: later)
        #expect(one.alerts.count == 1 && one.sent.count == 1)
    }

    @Test func runningOutIsToldOncePerWindow() {
        let wanted = QuotaAlert.Wanted(runOut: true)
        // 2 h into a 5 h window: 60 % used lasts 3 h 20 min.
        let t = Date(timeIntervalSince1970: reset - 3 * 3600)
        let r = due([window(60)], wanted, now: t)
        #expect(r.alerts.map(\.kind) == [.runOut] && r.sent == ["claude5 h@16667~"])
        #expect(abs(r.alerts[0].runsOutAt!.timeIntervalSince1970 - (reset - 6000)) < 1)
        #expect(due([window(70, reset: reset + 1)], sent: r.sent, wanted, now: t).alerts.isEmpty)
        #expect(due([window(39)], wanted, now: t).alerts.isEmpty)
        #expect(due([window(60)], wanted, now: Date(timeIntervalSince1970: reset - 4.5 * 3600)).alerts.isEmpty)  // too early
        #expect(due([window(60)], .init(threshold: 20, full: true, back: true), now: t).alerts.isEmpty)  // off
        #expect(due([window(100)], wanted, now: t).alerts.isEmpty)
        // The low alert says it all.
        #expect(due([window(85)], .init(threshold: 20, runOut: true), now: t).alerts.map(\.kind) == [.low])
        let stale = QuotaInfo(q: window(60), samples: [QuotaSample(provider: "claude", label: "5 h", t: t.timeIntervalSince1970 - 3600,
                                                                   used: 60, resets: reset, src: "live")], now: t)
        #expect(QuotaAlert.due([stale], sent: [], wanted: wanted, now: t).alerts.isEmpty)
    }

    @Test func theBudgetForecastNeedsAFewDaysAndABudgetLeft() {
        #expect(Store.willExceed(100, spent: 30, projection: 150, day: 5))
        #expect(!Store.willExceed(100, spent: 30, projection: 150, day: 4))
        #expect(!Store.willExceed(100, spent: 30, projection: 100, day: 20))
        #expect(!Store.willExceed(100, spent: 100, projection: 150, day: 20))
    }

    @Test func aMovingResetTimeDoesNotAlertTwice() {
        let first = due([window(85)])
        #expect(first.alerts.map(\.id) == ["claude5 h@16667"])
        for moved in [reset - 1, reset + 1.5, reset + 61, reset - 61] {
            let again = due([window(86, reset: moved)], sent: first.sent)
            #expect(again.alerts.isEmpty && again.sent == first.sent)
        }
        // Keys saved by earlier versions have the same format.
        #expect(due([window(85)], sent: ["claude5 h@16666"]).alerts.isEmpty)
    }

    @Test func aNewWindowAlertsAgain() {
        let sent = due([window(85)]).sent
        let next = due([window(85, reset: reset + 5 * 3600)], sent: sent, now: Date(timeIntervalSince1970: reset + 60))
        #expect(next.alerts.count == 1)
    }

    @Test func thresholdAndLimitAlertOnceEach() {
        let low = due([window(85)])
        let full = due([window(100)], sent: low.sent)
        #expect(full.alerts.map(\.kind) == [.full] && full.alerts.first?.id.hasSuffix("!") == true)
        #expect(due([window(100, reset: reset - 1)], sent: full.sent).alerts.isEmpty)
        #expect(due([window(79)]).alerts.isEmpty)
        #expect(due([window(80)]).alerts.count == 1)
    }

    @Test func windowsAndProvidersAreSeparate() {
        let all = [window(85), window(85, label: "7 j"), window(85, provider: "codex")]
        let first = due(all)
        #expect(first.alerts.count == 3)
        #expect(due(all, sent: first.sent).alerts.isEmpty)
        #expect(due(all, sent: due([window(85)]).sent).alerts.map(\.q) == Array(all.dropFirst()))
    }

    @Test func switchedOffAlertsAreNotRemembered() {
        let off = due([window(85)], threshold: 0)
        #expect(off.alerts.isEmpty && off.sent.isEmpty)
        #expect(due([window(100)], full: false).alerts.isEmpty)
        #expect(due([window(100)], threshold: 0).alerts.count == 1)
    }

    @Test func endedOrUndatedWindowsDoNotAlert() {
        var undated = window(85)
        undated.resetsAt = nil
        #expect(due([window(85, reset: now.timeIntervalSince1970), undated]).alerts.isEmpty)
    }

    @Test func aWeeklyAlertOutlivesManySessions() {
        let week = window(85, reset: reset + 7 * 86_400, label: "7 j")
        var sent: [String] = [], weekly = 0, sessions = 0
        // 33 sessions with two alerts each: more than the 40 entries kept before.
        for n in 0..<33 {
            let end = reset + Double(n) * 5 * 3600, t = Date(timeIntervalSince1970: end - 600)
            for used in [85.0, 100] {
                let r = due([window(used, reset: end), week], sent: sent, now: t)
                sent = r.sent
                weekly += r.alerts.filter { $0.q.label == "7 j" }.count
                sessions += r.alerts.filter { $0.q.label == "5 h" }.count
            }
        }
        #expect(weekly == 1 && sessions == 66)
        #expect(sent.count == 3)  // the weekly one and the two of the current session
    }

    @Test func oldAndUnreadableEntriesAreDropped() {
        #expect(due([], sent: ["claude5 h@1", "n'importe quoi", "claude5 h@16667!"]).sent == ["claude5 h@16667!"])
    }
}

@Suite(.serialized) @MainActor struct QuotaStoreTests {
    private func sample(_ n: Int) -> QuotaSample {
        QuotaSample(provider: "p", label: "5 h", t: Double(n), used: Double(n % 100), resets: 1e9, src: "live")
    }

    @Test func diskKeepsTheLastVersion() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        #expect(disk.load().isEmpty)
        // Big writes first: run side by side, they would finish after the small ones.
        for n in stride(from: 4000, through: 0, by: -200) {
            var x = sample(0)
            x.used = Double(n)
            disk.save([x] + (1...(n + 1)).map(sample), now: Date(timeIntervalSince1970: 0))
        }
        disk.wait()
        #expect(disk.load().first { $0.key == sample(0).key }?.used == 0)
    }

    private struct Refused: Error {}

    @Test func undecodableQuotaHistoryIsSetAside() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let broken = Data("[{\"provider\":".utf8)
        try broken.write(to: disk.url)
        #expect(disk.load().isEmpty)
        disk.save([sample(1)], now: Date(timeIntervalSince1970: 0))
        disk.wait()
        #expect(disk.load() == [sample(1)])
        #expect(disk.files.count == 2)
        #expect(try Data(contentsOf: #require(disk.files.last)) == broken)

        #expect(disk.reset { if $0 == disk.url { throw Refused() }; try FileManager.default.removeItem(at: $0) } == (false, false))
        #expect(disk.files == [disk.url] && disk.load() == [sample(1)])
        #expect(disk.reset(remove: FileManager.default.removeItem(at:)) == (true, true))
        #expect(disk.load().isEmpty)
    }

    @Test func unreadableQuotaHistoryIsKeptThenMerged() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let now = Date().timeIntervalSince1970
        func reading(_ ago: Double) -> QuotaSample {
            QuotaSample(provider: "p", label: "5 h", t: now - ago, used: ago, resets: now + 3600, src: "live")
        }
        disk.save([reading(60), reading(QuotaSample.kept + 60)])
        disk.wait()
        let access = { (mode: Int) in try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: disk.url.path) }
        try access(0o000)
        let store = Store(disk: disk, start: false)
        store.merge([reading(30)])
        store.flushAndWait()
        try access(0o600)
        #expect(Set(disk.load()) == [reading(60), reading(QuotaSample.kept + 60)])
        // The failed write is tried again without a new reading, and what could not be loaded comes back.
        for _ in 0..<200 where Set(disk.load()) != [reading(60), reading(30)] {
            store.flushAndWait()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(Set(disk.load()) == [reading(60), reading(30)])
        for _ in 0..<200 where store.quotaSamples.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Set(store.quotaSamples) == [reading(60), reading(30)])
    }

    @Test func erasingKeepsOnScreenWhatIsStillOnDisk() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let store = Store(disk: disk, start: false)
        let now = Date().timeIntervalSince1970
        store.merge([QuotaSample(provider: "p", label: "5 h", t: now, used: 10, resets: now + 3600, src: "live")])
        store.flushAndWait()
        #expect(store.resettableBytes() > 0)
        #expect(!store.resetHistory { _ in throw Refused() })
        #expect(store.quotas.count == 1 && disk.load().count == 1)
        #expect(store.resetHistory(remove: FileManager.default.removeItem(at:)))
        store.flushAndWait()
        #expect(store.quotas.isEmpty && disk.load().isEmpty && store.resettableBytes() == 0)
    }

    /// Puts back the preferences of the test process that the store writes.
    private func keepingPreferences(_ body: () -> Void) {
        let keys = ["alertedQuotas", "quotaAlert", "quotaAlertFull", "quotaAlertRunOut", "quotaAlertBack", "monthlyBudget",
                    "hidden", "projectBudgets", "projectBudgetsSent", "weekReport", "weekReportSent"], d = UserDefaults.standard
        let old = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { d.set(v, forKey: k) } }
        body()
    }

    @Test func aLiveReadingAlertsAtOnceAndOnlyOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [String] = []
            store.post = { notice, done in posted.append(notice.body); done(.sent) }
            store.quotaAlert = 20
            store.quotaAlertFull = true
            store.quotaAlertRunOut = false
            store.quotaAlertBack = false
            let provider = "test-" + UUID().uuidString
            // Just before a minute boundary, then just after it.
            let reset = (Date().timeIntervalSince1970 / 60).rounded(.up) * 60 + 7200
            @MainActor func read(_ used: Double, reset: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used,
                                    resetsAt: Date(timeIntervalSince1970: reset), source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(50, reset: reset, ago: 40)
            #expect(posted.isEmpty)
            read(85, reset: reset - 1, ago: 30)
            #expect(posted.count == 1 && posted.first?.hasPrefix("Il reste 15 % de quota.") == true)
            read(85, reset: reset - 1, ago: 30)  // the same reading again
            read(86, reset: reset + 1, ago: 20)
            store.apply(.failure(LiveError(message: "échec")))
            #expect(posted.count == 1)
            read(100, reset: reset, ago: 10)
            #expect(posted.count == 2 && posted.last?.hasPrefix("Limite atteinte.") == true)
        }
    }

    @Test func anAlertMacOSRefusedIsSentLater() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answers: [@MainActor (NoticeResult) -> Void] = []
            store.post = { notice, done in posted.append(notice); answers.append(done) }
            store.quotaAlert = 20
            store.quotaAlertFull = false
            store.quotaAlertRunOut = false
            store.quotaAlertBack = false
            let provider = "test-" + UUID().uuidString
            let reset = Date().addingTimeInterval(7200)
            @MainActor func read(_ used: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used, resetsAt: reset, source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(85, ago: 50)
            read(86, ago: 40)  // macOS has not answered yet
            #expect(posted.count == 1 && posted.first?.page == provider)
            answers[0](.refused)
            #expect(store.noticeProblem != nil)
            read(87, ago: 30)
            #expect(posted.count == 2 && posted.last?.id == posted.first?.id)
            answers[1](.sent)
            #expect(store.noticeProblem == nil)
            read(88, ago: 20)
            #expect(posted.count == 2)
        }
    }

    @Test func aQuotaBackIsToldUntilMacOSTakesIt() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.quotaAlert = 0
            store.quotaAlertFull = false
            store.quotaAlertRunOut = false
            store.quotaAlertBack = true
            let provider = "test-" + UUID().uuidString
            let reset = Date().addingTimeInterval(7200)
            @MainActor func read(_ used: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used, resetsAt: reset, source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(100, ago: 50)
            #expect(posted.isEmpty)
            read(0, ago: 40)
            #expect(posted.count == 1 && posted.first?.page == provider)
            #expect(posted.first?.body == "Le quota est de nouveau disponible.")
            answer = .sent
            read(1, ago: 30)
            #expect(posted.count == 2)
            read(2, ago: 20)
            #expect(posted.count == 2)
        }
    }

    /// Costs a known amount: the price of a million input tokens times `millions`.
    private func usage(_ provider: String, _ key: String, millions: Int = 1) -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-opus-4-1", project: (key as NSString).lastPathComponent,
                    day: Day.string(Date()), input: millions * 1_000_000, messages: 1, projectKey: key)
    }

    @Test func hiddenAgentsAndProjectsAreKeptButNotCounted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            store.post = { _, done in done(.sent) }
            store.monthlyBudget = 0
            let now = Date()
            func session(_ id: String, _ key: String) -> SessionInfo {
                SessionInfo(id: id, projectKey: key, project: key, model: "m", start: now, last: now,
                            messages: 1, tokens: 1, cost: 1, active: 0)
            }
            let scan = Scan(records: [usage("claude", "/w/a"), usage("claude", "/w/b"), usage("codex", "/w/a")],
                            hours: [HourBucket(provider: "claude", hour: 1, tokens: 1, cost: 1, projectKey: "/w/a"),
                                    HourBucket(provider: "codex", hour: 1, tokens: 1, cost: 1, projectKey: "/w/b")],
                            providers: ["claude", "codex"].map {
                                ProviderInfo(id: $0, name: $0.uppercased(), symbol: "x", status: .active(records: 1), paths: [])
                            },
                            sessions: [session("1", "/w/a"), session("2", "/w/b")])
            store.show(scan)
            let total = store.monthCost
            #expect(store.records.count == 3 && total > 0)

            store.hide(project: "/w/a", true)
            #expect(store.records.map(\.projectKey) == ["/w/b"])
            #expect(store.hours.map(\.projectKey) == ["/w/b"] && store.sessions.map(\.id) == ["2"])
            #expect(abs(store.monthCost - total / 3) < 1e-9)  // no figure kept from before
            #expect(store.all.records.count == 3 && store.allProjects.count == 2)
            #expect(store.projectName("/w/a") == "a")

            store.hide(provider: "claude", true)
            #expect(store.records.isEmpty && store.sessions.isEmpty && store.providers.map(\.id) == ["codex"])
            #expect(store.providerName("claude") == "CLAUDE" && store.all.providers.count == 2)
            #expect(Hidden.load() == Hidden(providers: ["claude"], projects: ["/w/a"]))

            // A new launch and a new scan hide the same things.
            let again = Store(disk: QuotaDisk(url: dir.appendingPathComponent("other.json")), start: false)
            again.show(scan)
            #expect(again.records.isEmpty)

            store.hide(project: "/w/a", false)
            store.hide(provider: "claude", false)
            #expect(store.records.count == 3 && Hidden.load().isEmpty)
        }
    }

    @Test func hidingAnAgentHidesItsQuotaWithoutAFalseAlert() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            store.monthlyBudget = 0
            store.quotaAlert = 0
            store.quotaAlertFull = true
            store.quotaAlertRunOut = false
            store.quotaAlertBack = true
            let provider = "test-" + UUID().uuidString
            func waiting() -> Bool {
                "\(UserDefaults.standard.object(forKey: "alertedQuotas") ?? "")".contains(provider + "|")
            }
            let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: 100,
                                resetsAt: Date().addingTimeInterval(7200), source: "live")
            store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-30))))
            let before = posted.count
            #expect(before == 1 && store.quotas.count == 1 && waiting())
            store.hide(provider: provider, true)
            #expect(store.quotas.isEmpty && posted.count == before && !waiting())
            store.hide(provider: provider, false)
            #expect(store.quotas.count == 1 && posted.count == before)
        }
    }

    private func noon(_ day: String, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    @Test func theWeekReportCoversTheLastFullWeek() throws {
        func week(_ day: String, _ hour: Int = 12, _ minute: Int = 0) throws -> [String]? {
            WeekReport.week(now: try noon(day, hour, minute)).map { [Day.string($0.from), Day.string($0.to)] }
        }
        // 2026-05-18 is a Monday.
        #expect(try week("2026-05-18", 7, 59) == nil)
        #expect(try week("2026-05-18", 8) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-19", 1) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-24", 23) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-25", 9) == ["2026-05-18", "2026-05-24"])
        // Over a new year, and over the changes of time in America and in Europe.
        #expect(try week("2027-01-04") == ["2026-12-28", "2027-01-03"])
        #expect(try week("2026-03-09") == ["2026-03-02", "2026-03-08"])
        #expect(try week("2026-03-30") == ["2026-03-23", "2026-03-29"])
        #expect(try week("2026-10-26") == ["2026-10-19", "2026-10-25"])
        #expect(try week("2026-11-02") == ["2026-10-26", "2026-11-01"])
    }

    private func spend(_ day: String, _ key: String, _ millions: Int, provider: String = "claude") -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-opus-4-1", project: (key as NSString).lastPathComponent,
                    day: day, input: millions * 1_000_000, messages: 1, projectKey: key)
    }

    @Test func theWeekReportSaysWhatWasSpent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-05-20")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            store.post = { _, _ in }
            @MainActor func body(_ rs: [UsageRecord]) -> String? {
                store.show(Scan(records: rs))
                return store.weekNotice(now: now)?.notice.body
            }
            let one = store.cost(spend("2026-05-11", "/w/a", 1))
            let old = spend("2026-05-01", "/w/a", 1), before = spend("2026-05-10", "/w/b", 2)
            let both = [spend("2026-05-11", "/w/a", 1), spend("2026-05-17", "/w/b", 3)]
            let outside = spend("2026-05-18", "/w/c", 50)

            #expect(body([]) == nil)
            #expect(body([old, before, outside]) == nil)  // nothing that week
            let start = "Du 11/05 au 17/05 : \(money(4 * one))"
            let top = "\nProjet principal : b, \(money(3 * one)) (75 %)."
            #expect(body([old, before, outside] + both) == start + ", +100 % par rapport aux 7 jours précédents." + top)
            #expect(body([old] + both) == start + ", rien les 7 jours précédents." + top)
            #expect(body(both) == start + ", historique trop court pour comparer." + top)
            #expect(store.weekNotice(now: now)?.monday == "2026-05-11")
            #expect(store.weekNotice(now: now)?.notice.page == "overview")

            // Usage without a project counts, but is never the main project.
            let none = spend("2026-05-12", "", 4)
            #expect(body([old, before, none] + both)?.hasSuffix("\nProjet principal : b, \(money(3 * one)) (38 %).") == true)
            #expect(body([old, before, none]) == start + ", +100 % par rapport aux 7 jours précédents.")

            // Hidden projects and agents are left out, of the comparison too.
            _ = body([old, before] + both)
            store.hide(project: "/w/b", true)
            #expect(store.weekNotice(now: now)?.notice.body
                    == "Du 11/05 au 17/05 : \(money(one)), rien les 7 jours précédents.\nProjet principal : a, \(money(one)) (100 %).")
            store.hide(provider: "claude", true)
            #expect(store.weekNotice(now: now) == nil)
        }
    }

    @Test func theWeekReportIsSentOnceAWeek() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let early = try noon("2026-05-18", 7), monday = try noon("2026-05-18", 8)
        let sunday = try noon("2026-05-24"), next = try noon("2026-05-25")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.show(Scan(records: [spend("2026-05-12", "/w/a", 1), spend("2026-05-20", "/w/a", 1)]))
            store.weekReportSent = ""
            store.weekReport = false
            store.checkWeek(now: monday)
            store.weekReport = true
            store.checkWeek(now: early)
            #expect(posted.isEmpty)

            store.checkWeek(now: monday)
            #expect(posted.count == 1 && store.weekReportSent == "")  // refused: tried again
            answer = .sent
            store.checkWeek(now: monday)
            store.checkWeek(now: sunday)
            #expect(posted.count == 2 && store.weekReportSent == "2026-05-11")
            store.checkWeek(now: next)
            store.checkWeek(now: next)
            #expect(posted.count == 3 && store.weekReportSent == "2026-05-18")
            #expect(posted[0].id == posted[1].id && posted[1].id != posted[2].id)
        }
    }

    @Test func projectBudgetsAlertOncePerLevelWithoutAGeneralBudget() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            for k in [Hidden.key, ProjectBudgetDisk.budgets, ProjectBudgetDisk.sent] { UserDefaults.standard.removeObject(forKey: k) }
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.monthlyBudget = 0
            let key = "/w/a, b|c"
            store.show(Scan(records: [usage("claude", key), usage("claude", "/w/other", millions: 50)]))
            let spent = store.cost(store.records[0])

            store.setBudget(0, project: key)
            #expect(store.budgetsFollowed.isEmpty && posted.isEmpty && store.projectBudgets[key] == 0)

            store.setBudget(spent / 0.9, project: key)
            #expect(posted.count == 1 && ProjectBudgetDisk.loadSent().isEmpty)  // refused: tried again
            answer = .sent
            store.checkProjectBudgets()
            store.checkProjectBudgets()
            #expect(posted.count == 2 && posted.last?.title.contains("80 %") == true)

            store.setBudget(spent, project: key)
            store.checkProjectBudgets()
            #expect(posted.count == 3 && posted.last?.title.contains("100 %") == true)
            #expect(ProjectBudgetDisk.load() == [key: spent] && ProjectBudgetDisk.loadSent().keys.sorted() == [key])

            // Hidden: kept, not followed. Without any usage left, it can still be found and removed.
            UserDefaults.standard.removeObject(forKey: ProjectBudgetDisk.sent)
            store.hide(project: key, true)
            #expect(store.budgetsFollowed.isEmpty && posted.count == 3 && store.projectBudgets[key] == spent)
            store.show(Scan())
            #expect(store.allProjects.map(\.key) == [key])
            store.setBudget(nil, project: key)
            store.hide(project: key, false)
            #expect(store.allProjects.isEmpty && ProjectBudgetDisk.load().isEmpty)
        }
    }

    @Test func hoursAndRecordsShareTheirProjectKeys() {
        func entry(_ key: String, _ project: String, _ dir: String?) -> Entry {
            Entry(key: key, ts: 1_780_000_000, model: "gpt-5", project: project, input: 10, output: 0,
                  cacheRead: 0, cacheWrite: 0, dir: dir)
        }
        let (records, hours) = Store.aggregate([(Codex(), ScanOutput(entries: [
            entry("1", "site", "/w/site"), entry("2", "site", nil), entry("3", "api", "/w/api"),
        ]))])
        #expect(Set(records.map(\.projectKey)) == ["/w/site", "/w/api"])
        #expect(Set(hours.map(\.projectKey)) == ["/w/site", "/w/api"])
        #expect(hours.reduce(0) { $0 + $1.tokens } == 30)
    }

    @Test func csvExportReportsAWriteError() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
        let url = dir.appendingPathComponent("export.csv")
        try store.writeCSV([], to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("day,provider,model"))
        #expect(throws: (any Error).self) { try store.writeCSV([], to: dir.appendingPathComponent("absent/export.csv")) }
    }

    @Test func quittingSavesTheLastReadings() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("quota.json")
        let store = Store(disk: QuotaDisk(url: url), start: false)
        let now = Date().timeIntervalSince1970
        let a = QuotaSample(provider: "p", label: "5 h", t: now - 20, used: 10, resets: now + 3600, src: "live")
        var b = a
        b.t = now - 10
        b.used = 12
        store.merge([a])
        store.merge([b])  // less than 10 min after the first write: only saved on quit
        store.flushAndWait()
        #expect(Set(QuotaDisk(url: url).load()) == [a, b])
        let reopened = Store(disk: QuotaDisk(url: url), start: false)
        #expect(reopened.quotas.map(\.usedPercent) == [12])
    }
}

@Suite struct ForecastTests {
    /// June 2026 starts on a Monday. Weekdays cost `weekday(date)`, weekends nothing, for the 8 weeks before `now`.
    func forecast(now: (day: Int, hour: Int), spent: Double, history days: Int = 56,
                  weekday: (Date) -> Double = { _ in 10 }) throws -> (MonthForecast, Date, Calendar) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(cal.date(from: DateComponents(year: 2026, month: 6, day: now.day, hour: now.hour)))
        let fmt = Forecast.formatter(cal)
        var daily: [String: Double] = [:]
        for back in 1...days {
            let d = try #require(cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: date)))
            let wd = cal.component(.weekday, from: d)
            daily[fmt.string(from: d)] = wd == 1 || wd == 7 ? 0 : weekday(d)
        }
        return (Forecast.month(spent: spent, daily: daily, now: date, calendar: cal), date, cal)
    }

    @Test func weekendsDoNotInflateTheMonth() throws {
        // Saturday 6, after a full working week: June has 22 weekdays at 10, so 220 in all.
        let (f, now, cal) = try forecast(now: (6, 12), spent: 50)
        #expect(f.byWeekday && f.value == 220)
        #expect(Store.projection(50, now: now, calendar: cal) > 270)  // what the straight line said
        #expect(!f.hasRange)  // every past week was the same
        // Monday 1 at noon: half a day spent, the rest of today still to come.
        #expect(try forecast(now: (1, 12), spent: 5).0.value == 220)
    }

    @Test func pastWeeksGiveTheRange() throws {
        let (f, _, _) = try forecast(now: (6, 12), spent: 50) { d in
            Calendar(identifier: .gregorian).component(.weekOfYear, from: d) % 2 == 0 ? 5 : 15
        }
        #expect(f.hasRange)
        #expect(f.low >= 50 && f.low < f.value && f.value < f.high)
    }

    @Test func tooLittleHistoryKeepsTheStraightLine() throws {
        let (f, now, cal) = try forecast(now: (20, 12), spent: 100, history: 10)
        #expect(!f.byWeekday && !f.hasRange)
        #expect(f.value == Store.projection(100, now: now, calendar: cal))
        // Idle days before the first spend are not history.
        let (g, _, _) = try forecast(now: (20, 12), spent: 0) { _ in 0 }
        #expect(!g.byWeekday)
    }

    @Test func quantilesInterpolate() {
        #expect(Forecast.quantile([], 0.25) == 1)
        #expect(Forecast.quantile([2], 0.75) == 2)
        #expect(Forecast.quantile([1, 2, 3, 4, 5], 0.25) == 2)
        #expect(Forecast.quantile([0.5, 1.5], 0.25) == 0.75)
    }
}
