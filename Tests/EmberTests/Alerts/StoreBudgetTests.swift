import Combine
import Foundation
import Testing

@testable import Ember

extension StoreTests {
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

    @Test func providerBudgetsAlertOncePerLevelAndSkipHiddenAIs() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            for k in [Hidden.key, ProviderBudgetDisk.budgets, ProviderBudgetDisk.sent] { UserDefaults.standard.removeObject(forKey: k) }
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            store.monthlyBudget = 0
            store.show(Scan(records: [usage("claude", "/w/a"), usage("codex", "/w/b", millions: 50)],
                            providers: [ProviderInfo(id: "claude", name: "Claude", symbol: "sparkle", status: .active(records: 1), paths: []),
                                        ProviderInfo(id: "codex", name: "Codex", symbol: "terminal", status: .active(records: 1), paths: [])]))
            let spent = store.cost(store.records.first { $0.provider == "claude" }!)

            store.setBudget(0, provider: "claude")
            #expect(store.providerBudgetsFollowed.isEmpty && posted.isEmpty && store.providerBudgets["claude"] == 0)

            store.setBudget(spent / 0.9, provider: "claude")
            store.checkProviderBudgets()
            #expect(posted.count == 1 && posted.last?.title.contains("Claude") == true && posted.last?.title.contains("80 %") == true)
            // Only Claude's spend counts, not Codex's.
            #expect(abs(store.providerBudgetsFollowed[0].spent - spent) < 0.0001)

            store.setBudget(spent, provider: "claude")
            #expect(posted.count == 2 && posted.last?.title.contains("100 %") == true)
            #expect(ProviderBudgetDisk.load() == ["claude": spent] && ProviderBudgetDisk.loadSent().keys.sorted() == ["claude"])

            // Hidden: kept, not followed.
            UserDefaults.standard.removeObject(forKey: ProviderBudgetDisk.sent)
            store.hide(provider: "claude", true)
            #expect(store.providerBudgetsFollowed.isEmpty && posted.count == 2)
            store.hide(provider: "claude", false)
            store.setBudget(nil, provider: "claude")
            #expect(ProviderBudgetDisk.load().isEmpty)
        }
    }
}
