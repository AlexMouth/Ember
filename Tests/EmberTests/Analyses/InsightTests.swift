import Foundation
import Testing

@testable import Ember

// MARK: - Cache savings, cost per message, two periods, settings backup

@Suite struct InsightTests {
    static let price = Price(input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75)

    func rec(_ provider: String = "claude", model: String = "m", project: String = "p", day: String = "2026-11-10",
             input: Int = 0, output: Int = 0, read: Int = 0, write: Int = 0, write1h: Int = 0, messages: Int = 0) -> UsageRecord {
        UsageRecord(provider: provider, model: model, project: project, day: day, input: input, output: output,
                    cacheRead: read, cacheWrite: write, cacheWrite1h: write1h, messages: messages, projectKey: project)
    }

    @Test func theCacheSavesWhatReadingCostsLessMinusTheWrites() {
        // 1M read at 0.3 instead of 3 saves 2.70; 100k written for 5 min costs 0.075 more; 100k for 1 h, 0.3 more.
        let r = rec(read: 1_000_000, write: 200_000, write1h: 100_000)
        #expect(abs(CacheSavings.saved(r, Self.price) - (2.7 - 0.075 - 0.3)) < 1e-9)
    }

    @Test func cacheSavingsPointAtTheProjectsThatUseItLeast() {
        let rs = [
            rec(project: "big", input: 100_000, read: 9_000_000),
            rec(project: "cold", input: 2_000_000, read: 100_000),
            rec(project: "tiny", input: 1_000, read: 0),
        ]
        let s = CacheSavings.make(rs, price: { _ in Self.price }, cost: { _ in 1 }, name: { $0.uppercased() })
        #expect(s.projects.map(\.key) == ["big", "cold", "tiny"])
        #expect(s.projects[0].name == "BIG")
        #expect(abs(s.saved - (9 + 0.1) * 2.7) < 1e-9)
        #expect(s.leastHelped.map(\.key) == ["cold"])  // "tiny" is too small to matter
        #expect(s.isWorthShowing)
        #expect(abs(s.hitRate - 9_100_000.0 / 11_201_000) < 1e-9)
    }

    @Test func messageCostsFollowEachAIWeekByWeek() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!  // a Wednesday
        let rs = [
            rec("claude", day: "2026-12-08", messages: 10),  // this week
            rec("claude", day: "2026-12-01", messages: 10),  // last week
            rec("claude", day: "2026-11-10", messages: 10),
            rec("codex", day: "2026-12-01", messages: 4),
            rec("codex", day: "2026-12-01", messages: 0),    // no message: left out
        ]
        let cost: (UsageRecord) -> Double = { $0.provider == "claude" ? ($0.day == "2026-12-01" ? 2 : 1) : 1 }
        let rows = MessageCost.make(selected: rs, all: rs, cost: cost, name: { $0 }, now: now, calendar: cal)
        #expect(rows.map(\.key) == ["codex", "claude"])
        let claude = rows[1]
        #expect(abs(claude.average - 4.0 / 30) < 1e-9)
        #expect(claude.weeks.count == ProjectWeeks.weeks)
        #expect(claude.weeks.last! == 0.1)
        #expect(claude.lastWeek == 0.2)
        #expect(claude.usual == 0.1)
        #expect(claude.change == "+100" + Lang.percent)
    }

    @Test func twoPeriodsAreComparedByAIProjectAndModel() {
        let a = [rec("claude", model: "opus", project: "web", day: "2026-10-03", input: 10, messages: 2),
                 rec("codex", model: "gpt", project: "app", day: "2026-10-04", input: 10, messages: 1)]
        let b = [rec("claude", model: "opus", project: "web", day: "2026-11-03", input: 10, messages: 5),
                 rec("claude", model: "sonnet", project: "new", day: "2026-11-03", input: 10, messages: 1)]
        let cost: (UsageRecord) -> Double = { $0.model == "opus" ? ($0.day < "2026-11" ? 2 : 6) : 1 }
        let r = Comparison.make(a: a, b: b, cost: cost, aiName: { $0.capitalized }, projectName: { $0 })
        #expect(r.a.cost == 3 && r.b.cost == 7)
        #expect(r.a.activeDays == 2 && r.b.activeDays == 1)
        #expect(r.b.perDay == 7)
        #expect(r.a.messages == 3 && r.b.messages == 6)
        #expect(r.ais.map(\.name) == ["Claude", "Codex"])
        #expect(r.ais[0].gap == 5)
        #expect(r.models.map(\.key) == ["opus", "gpt", "sonnet"])
        #expect(r.projects.first { $0.key == "new" }?.a == 0)
    }

    @Test func comparisonPresetsCoverMonthsAndWeeks() {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        let p = Comparison.presets(now: now, calendar: cal)
        #expect(p.count == 1 + 12 + 3)
        #expect(p[1].days == ("2026-11-01", "2026-11-30"))
        #expect(p[12].days.from == "2025-12-01")
        #expect(p[14].days == ("2026-11-30", "2026-12-06"))
        #expect(p[15].days == ("2026-11-09", "2026-11-15"))
        #expect(p[1].length == 30)
        #expect(p[0].inProgress(now: now) && !p[1].inProgress(now: now))
    }

    @MainActor @Test func settingsGoToAFileAndComeBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let prices = dir.appendingPathComponent("pricing-overrides.json").path
        try Data(#"{"m":{"input":1}}"#.utf8).write(to: URL(fileURLWithPath: prices))

        let name = "ember-backup-test-" + UUID().uuidString
        let from = UserDefaults(suiteName: name)!
        defer { from.removePersistentDomain(forName: name) }
        from.set(40.0, forKey: "monthlyBudget")
        from.set(["web": 12.0], forKey: ProjectBudgetDisk.budgets)
        from.set(false, forKey: "weekReport")
        from.set("2026-12", forKey: "monthReportSent")  // bookkeeping: stays out
        let file = try SettingsBackup.export(defaults: from, overridesPath: prices, language: "fr")

        let name2 = name + "-2"
        let to = UserDefaults(suiteName: name2)!
        defer { to.removePersistentDomain(forName: name2) }
        to.set(true, forKey: "liveClaude")
        try FileManager.default.removeItem(atPath: prices)
        let done = try SettingsBackup.restore(file, defaults: to, overridesPath: prices, language: "en")
        #expect(done.count == 3)
        #expect(done.pricesChanged)
        #expect(done.language == "fr")
        #expect(to.double(forKey: "monthlyBudget") == 40)
        #expect(to.dictionary(forKey: ProjectBudgetDisk.budgets) as? [String: Double] == ["web": 12])
        #expect(to.object(forKey: "weekReport") as? Bool == false)
        #expect(to.object(forKey: "monthReportSent") == nil)
        #expect(to.bool(forKey: "liveClaude"))  // not in the file: kept
        #expect(FileManager.default.contents(atPath: prices) == Data(#"{"m":{"input":1}}"#.utf8))

        #expect(throws: SettingsBackup.Failure.self) { try SettingsBackup.restore(Data("nope".utf8), defaults: to, overridesPath: nil) }
        let other = try PropertyListSerialization.data(fromPropertyList: ["app": "Other", "settings": [:]], format: .xml, options: 0)
        #expect(throws: SettingsBackup.Failure.self) { try SettingsBackup.restore(other, defaults: to, overridesPath: nil) }
    }
}
