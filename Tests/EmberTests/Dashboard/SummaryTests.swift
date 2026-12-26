import Foundation
import Testing

@testable import Ember

@Suite struct SummaryTests {
    private func summary(today: Double = 1.5) -> EmberSummary {
        EmberSummary(todayCost: today, monthCost: 12, monthProjection: 30, monthlyBudget: nil, usualDay: 2,
                     todayTokens: 1000, week: [.init(day: "2026-01-01", cost: today)],
                     agents: [.init(id: "claude", name: "Claude", today: today, week: today)],
                     quotas: [.init(provider: "claude", label: "5h", usedPercent: 40, resetsAt: nil, live: true)],
                     liveSessions: 1)
    }

    @Test func sameContentIgnoresTheWriteTime() {
        var a = summary(), b = summary()
        a.updatedAt = Date(timeIntervalSince1970: 0); b.updatedAt = Date()
        #expect(a.sameAs(b))
        #expect(!a.sameAs(summary(today: 2)))
    }

    @Test func fieldNamesStayStable() throws {
        let data = try JSONEncoder().encode(summary())
        let keys = Set((try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]).keys)
        // Other apps read these names: renaming one breaks them, so it needs a new `version`.
        #expect(keys.isSuperset(of: ["version", "updatedAt", "todayCost", "monthCost", "monthProjection",
                                     "todayTokens", "week", "agents", "quotas", "liveSessions"]))
    }
}
