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
        let keys = Set(SpecialPrice.long.keys).union(SpecialPrice.fast.keys).union(["anthropic/claude-sonnet-4-5", "anthropic/claude-opus-5-5", "openai/gpt-5.6-terra"])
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
        // Codex has a fast mode of its own: see codexFastModeAndLongRequests.
        for provider in ["cursor", "kiro", "gemini"] {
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
        // Every Claude model can search the web or run in the US; this Gemini has no rule.
        #expect(SpecialPrice.applies(to: result(.modelsDev, key: "anthropic/claude-sonnet-4-5")))
        #expect(!SpecialPrice.applies(to: result(.modelsDev, key: "google/gemini-2.0-flash")))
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

    @Test func claudeLogsGiveSearchesRegionAndSteps() throws {
        let steps = #","iterations":[{"type":"message","input_tokens":5,"cache_read_input_tokens":150000,"output_tokens":7},{"type":"message","input_tokens":1,"cache_creation_input_tokens":40,"cache_creation":{"ephemeral_1h_input_tokens":90},"output_tokens":2}]"#
        let es = ClaudeCode.parse(lines: [
            line("s", #","server_tool_use":{"web_search_requests":3,"web_fetch_requests":2},"inference_geo":"us""#),
            line("g", #","server_tool_use":{"web_search_requests":0},"inference_geo":"global""#),
            line("i", steps),
        ])
        let byKey = Dictionary(uniqueKeysWithValues: es.map { ($0.key, $0) })
        #expect(byKey["s|r"]?.searches == 3 && byKey["s|r"]?.region == "us")
        #expect(byKey["g|r"]?.searches == nil && byKey["g|r"]?.region == nil && byKey["g|r"]?.steps == nil)
        let i = try #require(byKey["i|r"]?.steps)
        #expect(byKey["i|r"]?.prompt == nil && i.map(\.prompt) == [150_005, 41] && i[1].cacheWrite1h == 40)
    }

    @Test func eachStepOfAnAnswerIsJudgedOnItsOwn() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        var e = entry(haiku, input: 6, output: 9, read: 150_000)
        e.prompt = nil
        e.steps = [Entry.Step(input: 5, output: 7, cacheRead: 150_000), Entry.Step(input: 1, output: 2, cacheRead: 0)]
        let r = UsageRecord(e, provider: "claude")
        // Only the first step is long: its tokens cost five times as much, the second one's do not.
        #expect(near(p.cost(r), (6 + 4 * 5 + 10 * (9 + 4 * 7) + 0.1 * (150_000 + 4 * 150_000)) / 1e6))
        e.steps = [Entry.Step(input: 3, output: 4, cacheRead: 75_000), Entry.Step(input: 3, output: 5, cacheRead: 75_000)]
        #expect(UsageRecord(e, provider: "claude").extra == nil)
    }

    @Test func usOnlyRequestsAndSearchesCostMore() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        var e = entry("claude-opus-5-5", input: 1_000, output: 100, read: 2_000, write: 300, oneHour: 100)
        e.region = "us"
        #expect(near(times(p, e), 1.1))
        e.fast = true
        #expect(near(times(p, e), 2.2))
        e.region = nil; e.fast = nil; e.searches = 4
        let r = UsageRecord(e, provider: "claude")
        var plain = r
        plain.extra = nil
        #expect(r.extra?.searches == 4 && near(p.cost(r) - p.cost(plain), 0.04))
        // Searches add up with the rest of the day.
        let (recs, _) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: [e, e]))])
        #expect(recs.first?.extra?.searches == 8)
        // Not for another vendor, nor with the user's own price.
        #expect(UsageRecord(e, provider: "gemini").extra == nil)
        let (own, ownDir) = try pricing(overrides: #"{"claude-opus-5-5": [1, 10, 0.1, 1.25]}"#)
        defer { try? FileManager.default.removeItem(at: ownDir) }
        #expect(near(own.cost(r), own.cost(plain)))
    }

    @Test func codexFastModeAndLongRequests() throws {
        let (p, dir) = try pricing()
        defer { try? FileManager.default.removeItem(at: dir) }
        func settings(_ tier: String?) -> Substring {
            let t = tier.map { #","service_tier":"\#($0)""# } ?? ""
            return Substring(#"{"type":"event_msg","payload":{"type":"thread_settings_applied","thread_settings":{"model":"gpt-5.6-terra"\#(t)}}}"#)
        }
        var n = 0  // one output token per request
        func tokens(_ input: Int, last: Int) -> Substring {
            n += 1
            return Substring(#"{"timestamp":"2026-11-20T12:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(input),"output_tokens":\#(n)},"last_token_usage":{"input_tokens":\#(last),"output_tokens":1}}}}"#)
        }
        let es = Codex.parse(lines: [Substring(#"{"type":"turn_context","payload":{"model":"gpt-5.6-terra"}}"#),
                                     tokens(10, last: 10), settings("priority"), tokens(30, last: 20),
                                     settings("default"), tokens(60, last: 5), settings("fast"), tokens(70, last: 10),
                                     settings(nil), tokens(80, last: 10)],
                             path: "/x/rollout-2026-11-20T10-00-00-0199a1b2-c3d4-7e5f-8a9b-0c1d2e3f4a5b.jsonl")
        #expect(es.map(\.fast) == [nil, true, nil, true, nil])
        // The size is known only when one request was made since the last total.
        #expect(es.map(\.prompt) == [10, 20, nil, 10, 10])
        #expect(near(times(p, es[1], "codex"), 2) && near(times(p, es[0], "codex"), 1))
        // GPT-5.4: above 272k prompt tokens, twice the input and one and a half the output.
        var long = entry("gpt-5.4", input: 200_000, output: 100, read: 72_001)
        long.prompt = 272_001
        let r = UsageRecord(long, provider: "codex")
        #expect(near(p.cost(r), (2 * 200_000 + 1.5 * 10 * 100 + 2 * 0.1 * 72_001) / 1e6))
        long.prompt = 272_000
        #expect(UsageRecord(long, provider: "codex").extra == nil)
    }
}
