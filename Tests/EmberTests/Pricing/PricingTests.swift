import Foundation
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
