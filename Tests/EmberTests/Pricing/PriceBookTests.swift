import Foundation
import Testing

@testable import Ember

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
