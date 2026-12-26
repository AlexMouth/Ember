import Combine
import Foundation
import Testing

@testable import Ember

extension StoreTests {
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

    @Test func csvExportReportsAWriteError() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
        let url = dir.appendingPathComponent("export.csv")
        try store.writeCSV([], to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("day,provider,model"))
        #expect(throws: (any Error).self) { try store.writeCSV([], to: dir.appendingPathComponent("absent/export.csv")) }
    }

    @Test func theMonthReportCoversTheLastFullMonth() throws {
        func month(_ day: String, _ hour: Int = 12) throws -> [String]? {
            MonthReport.month(now: try noon(day, hour)).map { [Day.string($0.from), Day.string($0.to)] }
        }
        #expect(try month("2026-12-01", 7) == nil)
        #expect(try month("2026-12-01", 8) == ["2026-11-01", "2026-11-30"])
        #expect(try month("2026-03-15") == ["2026-02-01", "2026-02-28"])
        #expect(try month("2027-01-02") == ["2026-12-01", "2026-12-31"])
        #expect(MonthReport.change(130, before: 100) == "+30" + Lang.percent)
        #expect(MonthReport.change(50, before: 100) == "−50" + Lang.percent)
        #expect(MonthReport.change(50, before: 0) == nil)
    }

    @Test func theMonthReportSaysWhatWasSpentAndIsSentOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-12-03")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            let one = store.cost(spend("2026-11-03", "/w/a", 1))
            store.show(Scan(records: [spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3)]))
            let claude = store.providerName("claude")
            let tail = "\nIA principale : \(claude), \(money(4 * one)) (100 %).\nProjet principal : b, \(money(3 * one)).\nJour le plus chargé : 14/11, \(money(3 * one))."
            #expect(store.monthNotice(now: now)?.notice.body == "Novembre : \(money(4 * one))." + tail)  // no October to compare with
            store.show(Scan(records: [spend("2026-10-01", "/w/a", 1), spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3)]))
            #expect(store.monthNotice(now: now)?.notice.body == "Novembre : \(money(4 * one)), +300 % par rapport à octobre." + tail)
            #expect(store.monthNotice(now: now)?.month == "2026-11")

            store.monthReportSent = ""
            store.monthReport = false
            store.checkMonth(now: now)
            #expect(posted.isEmpty)
            store.monthReport = true
            store.checkMonth(now: now)
            store.checkMonth(now: now)
            #expect(posted.count == 1 && store.monthReportSent == "2026-11")
            #expect(posted[0].id == "month 2026-11")
        }
    }

    @Test func theSubscriptionValueComparesUseAndPrice() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = SubscriptionValue(price: 100, spent: 340)
        #expect(v.saved == 240 && v.multiple == 3.4 && v.paysOff)
        #expect(v.sentence == "Ce mois-ci, ton abonnement t'a fait économiser 240\u{00A0}$.")
        #expect(!SubscriptionValue(price: 100, spent: 40).paysOff)
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            let today = Day.string(Date())
            store.show(Scan(records: [spend(today, "/w/a", 2), spend(today, "/w/a", 5, provider: "codex")]))
            store.subscriptionPrice = 0
            #expect(store.subscriptionValue == nil)
            store.subscriptionPrice = 20
            #expect(store.subscriptionValue?.spent == store.cost(spend(today, "/w/a", 2)))  // Claude only
            store.hide(provider: "claude", true)
            #expect(store.subscriptionValue == nil)
        }
    }

    @Test func theModelAdviceComparesWithACheaperModel() {
        let rs = [UsageRecord(provider: "claude", model: "claude-opus-4-8", project: "a", day: "2026-11-02", input: 1, messages: 1, projectKey: "/w/a"),
                  UsageRecord(provider: "claude", model: "claude-fable-5", project: "a", day: "2026-11-02", input: 2, messages: 1, projectKey: "/w/a"),
                  UsageRecord(provider: "claude", model: "claude-sonnet-4-5", project: "a", day: "2026-11-02", input: 3, messages: 1, projectKey: "/w/a")]
        let a = ModelAdvice.make(rs, cost: { _ in 10 }, price: { $0.model == ModelAdvice.cheaper ? 6 : 99 })
        #expect(a.spent == 20 && a.cheaper == 12 && a.families == ["Fable", "Opus"])
        #expect(abs(a.share - 0.4) < 1e-9 && a.isWorthShowing)
        #expect(a.sentence(onPlan: false) == "Avec Sonnet au lieu de Fable et Opus, cette dépense de 20,00\u{00A0}$ aurait coûté 12,00\u{00A0}$ (−40 %).")
        // With a subscription the price does not move: only the quota does, so no dollars.
        #expect(!a.sentence(onPlan: true).contains("$") && a.sentence(onPlan: true).contains("40 %"))
        // Never "cheaper" at a higher price, and too little spend is not worth showing.
        #expect(ModelAdvice.make(rs, cost: { _ in 10 }, price: { _ in 12 }).spent == 0)
        #expect(!ModelAdvice.make(rs, cost: { _ in 1 }, price: { _ in 0.5 }).isWorthShowing)
        // With the real prices, Sonnet is cheaper than Opus.
        let real = ModelAdvice.make([UsageRecord(provider: "claude", model: "claude-opus-4-8", project: "a", day: "2026-11-02", input: 1_000_000, messages: 1, projectKey: "/w/a")],
                                    cost: { Pricing.shared.cost($0) })
        #expect(real.spent > real.cheaper && real.cheaper > 0)
    }

    @Test func projectsAreFollowedWeekAfterWeek() throws {
        let now = try noon("2026-12-03")  // a Thursday
        let cal = Calendar.current
        let starts = ProjectWeeks.starts(now: now, calendar: cal)
        #expect(starts.count == ProjectWeeks.weeks)
        func day(_ week: Int) -> String { Day.string(starts[week]) }
        var rs: [UsageRecord] = []
        for w in 2..<6 { rs.append(spend(day(w), "/w/a", 1)) }   // four usual weeks
        rs.append(spend(day(6), "/w/a", 2))                         // last week: twice as much
        rs.append(spend(day(7), "/w/a", 1))                         // this week
        for (i, k) in ["/w/b", "/w/c", "/w/d", "/w/e", "/w/f", "/w/g"].enumerated() { rs.append(spend(day(6), k, 6 - i)) }
        let cost = { (r: UsageRecord) in Double(r.input) / 1_000_000 }
        let rows = ProjectWeeks.make(rs, cost: cost, name: { ($0 as NSString).lastPathComponent }, now: now, calendar: cal)
        #expect(rows.count == ProjectWeeks.top)
        #expect(!rows.contains { $0.key == "/w/g" })
        let a = try #require(rows.first { $0.key == "/w/a" })
        #expect(a.costs == [0, 0, 1, 1, 1, 1, 2, 1] && a.lastWeek == 2 && a.usual == 1)
        #expect(a.change == "+100" + Lang.percent)
        // A project that started last week has no usual week to compare with.
        #expect(rows.first { $0.key == "/w/b" }?.change == nil)
    }

    @Test func theMonthlyPDFHasTheRightNumbers() throws {
        let cost = { (r: UsageRecord) in Double(r.input) / 1_000_000 }
        let rs = [spend("2026-10-01", "/w/a", 2), spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3),
                  spend("2026-11-14", "/w/b", 1, provider: "codex")]
        let d = try #require(MonthPDFData.make(rs, month: try noon("2026-11-20"), cost: cost, aiName: { $0.uppercased() },
                                               subscriptionPrice: 2, now: try noon("2026-12-03")))
        #expect(d.key == "2026-11" && d.total == 5 && d.days.count == 30 && d.activeDays == 2)
        #expect(d.change == "+150" + Lang.percent)
        #expect(d.ais.map(\.name) == ["CLAUDE", "CODEX"] && d.projects.map(\.name) == ["b", "a"])
        #expect(d.busiest?.cost == 4 && !d.inProgress)
        #expect(d.subscription == SubscriptionValue(price: 2, spent: 4))
        // Without the month before, no change; an empty month makes no report.
        #expect(MonthPDFData.make(Array(rs.dropFirst()), month: try noon("2026-11-20"), cost: cost, aiName: { $0 })?.change == nil)
        #expect(MonthPDFData.make(rs, month: try noon("2026-09-10"), cost: cost, aiName: { $0 }) == nil)
    }

    @Test func theMonthlyPDFIsWritten() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let d = try #require(MonthPDFData.make([spend("2026-11-03", "/w/a", 1)], month: try noon("2026-11-20"),
                                               cost: { Double($0.input) / 1_000_000 }, aiName: { $0 }))
        let url = dir.appendingPathComponent("r.pdf")
        try MonthPDF.write(d, to: url)
        let data = try Data(contentsOf: url)
        #expect(data.starts(with: Array("%PDF".utf8)) && data.count > 1000)
    }
}
