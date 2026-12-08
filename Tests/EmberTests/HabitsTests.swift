import Foundation
import Testing

@testable import Ember

/// Project groups, project statements, the monthly goal, day notes, quiet days and the evening summary.
@Suite struct HabitsTests {
    private func noon(_ day: String, _ hour: Int = 12) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: start))
    }

    private func spend(_ day: String, _ key: String, _ millions: Int, model: String = "claude-opus-4-1") -> UsageRecord {
        UsageRecord(provider: "claude", model: model, project: (key as NSString).lastPathComponent,
                    day: day, input: millions * 1_000_000, messages: 2, projectKey: key)
    }

    private let cost = { (r: UsageRecord) in Double(r.input) / 1_000_000 }

    @Test func groupsAddUpTheirProjects() {
        let rs = [spend("2026-11-01", "/w/a", 2), spend("2026-11-02", "/w/b", 3), spend("2026-11-02", "/w/c", 4),
                  spend("2026-11-03", "/w/d", 1)]
        let groups = ["/w/a": "Perso", "/w/b": "Perso", "/w/c": "Client A"]
        let t = ProjectGroups.totals(rs, groups: groups, cost: cost)
        #expect(t.map(\.name) == ["Perso", "Client A", ""])
        #expect(t.map(\.cost) == [5, 4, 1] && t.map(\.projects) == [2, 1, 1])
        #expect(ProjectGroups.names(groups) == ["Client A", "Perso"])
        #expect(ProjectGroups.records(rs, group: "Perso", groups: groups).count == 2)
        #expect(ProjectGroups.clean("  ") == nil && ProjectGroups.clean(" Perso ") == "Perso")
    }

    @Test func aStatementListsTheDaysAndModelsOfTheMonth() throws {
        let rs = [spend("2026-10-30", "/w/a", 9), spend("2026-11-03", "/w/a", 1), spend("2026-11-03", "/w/a", 2, model: "claude-sonnet-4-5"),
                  spend("2026-11-14", "/w/a", 3)]
        let d = try #require(ProjectInvoiceData.make(rs, title: "a", projects: [], month: try noon("2026-11-20"), cost: cost,
                                                     now: try noon("2026-12-03")))
        #expect(d.key == "2026-11" && d.total == 6 && d.messages == 6 && !d.inProgress)
        #expect(d.days.map(\.cost) == [3, 3] && d.days.map { Day.string($0.date) } == ["2026-11-03", "2026-11-14"])
        #expect(d.models.map(\.name) == ["claude-opus-4-1", "claude-sonnet-4-5"])
        #expect(ProjectInvoiceData.make(rs, title: "a", projects: [], month: try noon("2026-09-10"), cost: cost) == nil)
    }

    @Test func theGoalComparesWithAFullLastMonth() throws {
        let daily = ["2026-10-01": 50.0, "2026-10-20": 50, "2026-11-05": 20]
        let g = try #require(MonthGoal.make(percent: 20, daily: daily, firstDay: "2026-10-01", projection: 60, now: try noon("2026-11-15")))
        #expect(g.lastMonth == 100 && g.target == 80 && g.spent == 20)
        #expect(g.allowedToDate == 40 && g.onTrack && g.projectionOK)
        #expect(g.projectedChange == "−40" + Lang.percent)
        // Over the pace and over the target.
        let over = try #require(MonthGoal.make(percent: 50, daily: daily.merging(["2026-11-06": 30]) { $1 }, firstDay: "2026-10-01",
                                               projection: 120, now: try noon("2026-11-15")))
        #expect(!over.onTrack && !over.projectionOK)
        // No goal, a last month only partly known, or one that cost nothing: nothing to follow.
        #expect(MonthGoal.make(percent: 0, daily: daily, firstDay: "2026-10-01", projection: 60, now: try noon("2026-11-15")) == nil)
        #expect(MonthGoal.make(percent: 20, daily: daily, firstDay: "2026-10-02", projection: 60, now: try noon("2026-11-15")) == nil)
        #expect(MonthGoal.make(percent: 20, daily: ["2026-11-05": 20], firstDay: "2026-09-01", projection: 60, now: try noon("2026-11-15")) == nil)
    }

    @Test func notesAreCleanedAndPickedByDate() {
        #expect(DayNotes.clean("   ") == nil)
        #expect(DayNotes.clean("  Lancement  ") == "Lancement")
        #expect(DayNotes.clean(String(repeating: "x", count: 200))?.count == DayNoteDisk.maxLength)
        let notes = ["2026-11-30": "fin", "2026-11-01": "début", "2026-12-01": "après", "2026-10-31": "avant"]
        let picked = DayNotes.between(notes, from: "2026-11-01", to: "2026-12-01")
        #expect(picked.map(\.day) == ["2026-11-01", "2026-11-30"] && picked.map(\.text) == ["début", "fin"])
    }

    @Test func theMonthlyPDFKeepsTheNotesOfItsMonth() throws {
        let d = try #require(MonthPDFData.make([spend("2026-11-03", "/w/a", 1)], month: try noon("2026-11-20"), cost: cost, aiName: { $0 },
                                               notes: ["2026-11-03": "sortie", "2026-12-02": "autre mois"]))
        #expect(d.notes.map(\.text) == ["sortie"])
    }

    @Test func quietDaysCountTheStreakAndTheMonth() throws {
        // Active on the 1st, 2nd and 5th; nothing since. Today is the 8th.
        let daily = ["2026-11-01": 4.0, "2026-11-02": 2, "2026-11-05": 6, "2026-11-06": 0.001]
        let q = try #require(QuietDays.make(daily: daily, firstDay: "2026-10-20", now: try noon("2026-11-08")))
        #expect(q.streak == 3)               // 6th (below a cent), 7th, 8th
        #expect(q.longest == 3)              // 3rd–4th is 2, 6th–8th is 3
        #expect(q.activeDays == 3 && q.knownDays == 8)
        #expect(q.perActiveDay == 4)
        #expect(q.lastQuiet == "2026-11-07")
        #expect(q.dots.count == 30 && q.dots[8].state == .future && q.dots[0].state == .active && q.dots[2].state == .quiet)
        // A day with spend today ends the streak; days before the history are unknown.
        let busy = try #require(QuietDays.make(daily: daily.merging(["2026-11-08": 1]) { $1 }, firstDay: "2026-11-02", now: try noon("2026-11-08")))
        #expect(busy.streak == 0 && busy.dots[0].state == .unknown && busy.knownDays == 7)
        #expect(QuietDays.make(daily: daily, firstDay: nil) == nil)
    }

    @MainActor @Test func theEveningSummaryWaitsForTheHour() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
        store.records = [spend("2026-11-05", "/w/a", 1)]
        let hour = store.eveningHour
        #expect(store.eveningNotice(now: try noon("2026-11-08", max(hour - 1, 0))) == nil || hour == 0)
        let quiet = try #require(store.eveningNotice(now: try noon("2026-11-08", min(hour, 23))))
        #expect(quiet.id == "evening 2026-11-08")
        #expect(quiet.body.contains("3"))      // three quiet days in a row
        store.records.append(spend("2026-11-08", "/w/a", 1))
        let busy = try #require(store.eveningNotice(now: try noon("2026-11-08", min(hour, 23))))
        #expect(busy.body.contains("\n") && busy.body != quiet.body)
    }

    @Test func theTokenTipGivesTheExactCountAndItsSplit() {
        let rs = [UsageRecord(provider: "claude", model: "m", project: "p", day: "2026-11-01", input: 1_200, output: 34, cacheRead: 1_000_000, cacheWrite: 5),
                  UsageRecord(provider: "codex", model: "m", project: "p", day: "2026-11-02", input: 800, output: 66)]
        let split = TokenSplit.of(rs)
        #expect(split == TokenSplit(input: 2_000, output: 100, cacheRead: 1_000_000, cacheWrite: 5))
        #expect(split.total == 1_002_105)
        #expect(split.parts.map(\.value) == [2_000, 100, 1_000_000, 5])
    }
}

@Test func theFirstSearchAnnouncesNothingThenNewAIsAreAnnouncedOnce() {
    let first = Store.newAIs(installed: ["claude", "ollama"], seen: [:], now: 1000)
    #expect(first.fresh.isEmpty)
    #expect(first.seen == ["claude": 0, "ollama": 0])
    let next = Store.newAIs(installed: ["claude", "ollama", "goose"], seen: first.seen, now: 2000)
    #expect(next.fresh == ["goose"])
    #expect(next.seen["goose"] == 2000)
    #expect(Store.newAIs(installed: ["claude", "goose"], seen: next.seen, now: 3000).fresh.isEmpty)
}

@Test func commandLineToolsAreLookedForWhereTheyGetInstalled() {
    let probes = Discovery.cli("goose")
    #expect(probes.contains("/opt/homebrew/bin/goose"))
    #expect(probes.contains("~/.local/bin/goose"))
    let goose = Discovery.catalog.first { $0.0 == "goose" }
    #expect(goose?.3.contains("/usr/local/bin/goose") == true)
    #expect(Set(Discovery.catalog.map(\.0)).count == Discovery.catalog.count)
}
