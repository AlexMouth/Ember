import Foundation
import Testing

@testable import Ember

@Suite struct CurrencyTests {
    @Test func eurosNeedAPlausibleRate() {
        #expect(Currency.make(choice: "usd", rate: 0.9) == .dollar)
        #expect(Currency.make(choice: nil, rate: 0.9) == .dollar)
        for bad in [0, -1, 0.1, 90, .nan] { #expect(Currency.make(choice: "eur", rate: bad) == .dollar) }
        #expect(Currency.make(choice: "eur", rate: 0.9).euros == 0.9)
    }

    @Test func amountsAreConvertedButVendorPricesStayInDollars() {
        Currency.$forced.withValue(Currency(euros: 0.5)) {
            #expect(amount(10, digits: 2).contains("€") && amount(10, digits: 2).contains("5"))
            #expect(!money(10).contains("$"))
            #expect(inDollars("10.00").contains("$") && inDollars("10.00").contains("10"))
        }
        Currency.$forced.withValue(.dollar) { #expect(money(10).contains("$")) }
    }

    @Test func aTypedAmountIsKeptInDollars() {
        let c = Currency(euros: 0.5)
        #expect(c.stored(c.shown(42)) == 42)
        #expect(c.stored(10) == 20)
    }
}
