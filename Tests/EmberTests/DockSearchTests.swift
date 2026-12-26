import AppKit
import Foundation
import Testing

@testable import Ember

@Suite struct DockSearchTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func info(_ label: String, used: Double, age: Double = 60) -> QuotaInfo {
        let reset = now.addingTimeInterval(7200)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"),
                         samples: [QuotaSample(provider: "claude", label: label, t: now.timeIntervalSince1970 - age, used: used,
                                               resets: reset.timeIntervalSince1970, src: "live")], now: now)
    }

    private func session(_ id: String, _ title: String?, project: String = "site", last: Double = 2, provider: String = "claude") -> SessionInfo {
        SessionInfo(id: id, projectKey: "/w/" + project, project: project, model: "claude-sonnet-4-5", start: Date(timeIntervalSince1970: 1),
                    last: Date(timeIntervalSince1970: last), messages: 1, tokens: 3, cost: 0.5, active: 1, provider: provider, title: title)
    }

    // MARK: Badge

    @Test func theBadgeShowsTheTightestQuotaOrTheSpendOfTheDay() {
        Discreet.$forced.withValue(false) {
            let infos = [info("5 h", used: 20), info("Hebdo", used: 70)]
            #expect(DockBadge.none.text(infos: infos, today: 5) == nil)
            #expect(DockBadge.quota.text(infos: infos, today: 5) == pct(30))
            #expect(DockBadge.quota.text(infos: [], today: 5) == nil)
            #expect(DockBadge.quota.text(infos: [info("5 h", used: 20, age: 90_000)], today: 0)?.hasSuffix(" ?") == true)
            #expect(DockBadge.cost.text(infos: infos, today: 0) == nil)
            #expect(DockBadge.cost.text(infos: infos, today: 4.256) == amount(4.256, digits: 2))
            #expect(DockBadge.cost.text(infos: infos, today: 42.4) == amount(42.4, digits: 0))
        }
        Discreet.$forced.withValue(true) {
            #expect(DockBadge.cost.text(infos: [], today: 42) == nil)
            #expect(DockBadge.quota.text(infos: [info("5 h", used: 20)], today: 42) == pct(80))
        }
        #expect(SettingsBackup.keys.contains(DockBadge.key))
    }

    // MARK: Dock menu

    @Test func theDockMenuListsTheLatestConversationsWithShortTitles() {
        let all = (1...7).map { session("\($0)", "T\($0)", last: Double($0)) }
        #expect(DockMenu.recent(all.shuffled()).map(\.id) == ["7", "6", "5", "4", "3"])
        Discreet.$forced.withValue(false) {
            #expect(DockMenu.title(session("a", "Un titre")) == "Un titre — site")
            #expect(DockMenu.title(session("a", nil)) == "site")
            #expect(DockMenu.title(session("a", String(repeating: "x", count: 80))) == String(repeating: "x", count: 45) + "… — site")
        }
        Discreet.$forced.withValue(true) { #expect(!DockMenu.title(session("a", "Un titre")).contains("titre")) }
    }

    @Test @MainActor func aDockLineRunsItsAction() {
        var ran = 0
        let item = DockItem("Test") { ran += 1 }
        #expect(item.target === item && item.action != nil)
        item.pick()
        #expect(ran == 1)
    }

    // MARK: ⌘K

    private var items: [QuickItem] {
        Discreet.$forced.withValue(false) {
            [QuickItem(target: .page("overview"), title: "Aperçu"), QuickItem(target: .page("claude"), title: "Claude Code", provider: "claude"),
             QuickItem(target: .project("/w/ember"), title: "Ember"), QuickItem(target: .project("/w/site"), title: "site")]
                + QuickSearch.conversations([session("a", "Réparer le menu", last: 5), session("b", "Site : nouveau menu", project: "ember", last: 9)]) { _ in "Claude Code" }
                + QuickSearch.settings
        }
    }

    private func titles(_ q: String) -> [String] { QuickSearch.find(q, in: items).map(\.title) }

    @Test func searchIgnoresCaseAndAccentsAndNeedsEveryWord() {
        #expect(titles("apercu").first == "Aperçu")
        #expect(titles("REPARER menu") == ["Réparer le menu"])
        #expect(titles("reparer zzz").isEmpty)
        #expect(titles("devise").contains("Afficher les montants en"))  // found by a word that is not shown
    }

    @Test func theBestMatchComesFirst() {
        #expect(titles("ember").first == "Ember")
        #expect(QuickSearch.find("budget", in: items).first?.target == .setting(.alerts, .budgets, advanced: false))
        #expect(titles("claude").first == "Claude Code")
        #expect(titles("menu").firstIndex(of: "Site : nouveau menu")! < titles("menu").firstIndex(of: "Contenu du menu")!)
    }

    @Test func anEmptySearchShowsTheLatestConversationsThenThePages() {
        #expect(titles("  ") == ["Site : nouveau menu", "Réparer le menu", "Aperçu", "Claude Code"])
    }

    @Test func eachKindIsLimitedAndEveryLineIsUnique() {
        let many = QuickSearch.conversations((1...30).map { session("\($0)", "Menu \($0)", last: Double($0)) }) { $0 }
        #expect(QuickSearch.find("menu", in: many).count == QuickSearch.limit)
        #expect(Set(items.map(\.id)).count == items.count)
    }

    @Test func discreetModeKeepsTitlesOutOfTheSearch() {
        Discreet.$forced.withValue(true) {
            let found = QuickSearch.conversations([session("a", "Secret")]) { _ in "Claude" }
            #expect(found[0].title == "site")
            #expect(QuickSearch.find("secret", in: found).isEmpty)
        }
    }

    @Test func projectsAreListedOnceMostRecentFirst() {
        let r = { (p: String, day: String) in UsageRecord(provider: "claude", model: "m", project: p, day: day, input: 1, output: 0, projectKey: p) }
        #expect(QuickSearch.projects([r("a", "2026-12-01"), r("b", "2026-12-03"), r("a", "2026-12-02"), r("", "2026-12-04")]).map(\.title) == ["b", "a"])
    }

    /// The search names settings by hand: a title changed in the settings window must be changed there too.
    @Test func everySettingFoundExistsInTheSettingsWindow() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Ember")
        let source = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "QuickSearch.swift" }
            .map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        for i in QuickSearch.settings { #expect(source.contains("tr(\"\(i.title)\"") || source.contains("\"\(i.title)\""), "\(i.title)") }
    }

    @Test func arrowsGoRoundAndClosingForgetsTheQuery() {
        let s = QuickSearchState()
        s.open(items)
        let n = s.results.count
        #expect(s.shown && s.index == 0 && n == 4)
        s.move(-1)
        #expect(s.index == n - 1)
        s.move(1)
        #expect(s.index == 0)
        s.move(1)
        s.query = "ember"
        #expect(s.index == 0 && s.selected?.title == "Ember")
        s.close()
        #expect(!s.shown && s.query.isEmpty && s.selected == nil)
        #expect(QuickSearchState.key(53) == .close && QuickSearchState.key(76) == .open && QuickSearchState.key(0) == nil)
    }

    @Test func aProjectOutsideThePeriodShownOpensOverEveryDate() throws {
        let d = try #require(UserDefaults(suiteName: "ember-test-\(UUID().uuidString)"))
        let ui = DashState(defaults: d)
        let old = UsageRecord(provider: "claude", model: "m", project: "p", day: "2020-01-01", input: 1, output: 0, projectKey: "/w/p")
        ui.period.range = .custom
        ui.model = "x"
        ui.show(project: old.projectKey, records: [old])
        #expect(ui.sel == "overview" && ui.project == old.projectKey && ui.model == nil && ui.period.range == .all)
        ui.period.range = .custom
        ui.period.from = try #require(Day.date("2019-12-01"))
        ui.show(project: old.projectKey, records: [old])
        #expect(ui.period.range == .custom)
    }
}
