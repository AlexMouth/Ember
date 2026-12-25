import AppKit
import Foundation
import Testing
import UserNotifications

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

@Suite struct SidebarTests {
    @Test func commandAndADigitOpenThePageByPosition() {
        let s = Sidebar()  // overview, analyses, compare, sources
        #expect(s.pages == ["overview", "analyses", "compare", "sources"])
        #expect(s.page(key: 18, modifiers: .command) == "overview")
        #expect(s.page(key: 21, modifiers: [.command, .capsLock]) == "sources")
        #expect(s.page(key: 84, modifiers: [.command, .numericPad]) == "analyses")
        #expect(s.page(key: 23, modifiers: .command) == nil)  // no fifth page
        #expect(s.page(key: 18, modifiers: []) == nil)
        #expect(s.page(key: 18, modifiers: [.command, .shift]) == nil)
        #expect(s.shortcut("compare") == "⌘3" && s.shortcut("nope") == nil)
    }
}

@Suite struct SessionPinsTests {
    private func session(_ id: String) -> SessionInfo {
        SessionInfo(id: id, projectKey: "/w", project: "w", model: "m", start: .distantPast, last: .distantPast, messages: 1, tokens: 1, cost: 1,
                    active: 1, provider: "claude")
    }

    @Test func pinnedConversationsComeFirstInTheSameOrder() {
        let all = ["a", "b", "c", "d"].map(session)
        #expect(SessionPins.first(all, pins: ["d", "b", "gone"]).map(\.id) == ["b", "d", "a", "c"])
        #expect(SessionPins.first(all, pins: []).map(\.id) == ["a", "b", "c", "d"])
    }

    @Test func aPinTogglesAndTheOldestLeavesWhenFull() {
        var saved = SessionPins.toggle("a", in: "")
        saved = SessionPins.toggle("b", in: saved)
        #expect(SessionPins.list(SessionPins.toggle("a", in: saved)) == ["b"])
        for i in 0..<SessionPins.max { saved = SessionPins.toggle("n\(i)", in: saved) }
        #expect(SessionPins.list(saved).count == SessionPins.max && !SessionPins.list(saved).contains("a"))
    }
}

@Suite struct NoticeActionTests {
    private let open = UNNotificationDefaultActionIdentifier

    @Test func eachButtonAsksForItsAction() {
        let plain = Notice(title: "", body: "", id: "x", page: "claude"), about = Notice(title: "", body: "", id: "y", page: "claude", session: "s1")
        #expect(NoticeAction.request(action: open, info: NoticeAction.info(about)) == .page("claude"))
        #expect(NoticeAction.request(action: "pause", info: NoticeAction.info(plain)) == .pause)
        #expect(NoticeAction.request(action: "conversation", info: NoticeAction.info(about)) == .conversation(id: "s1", page: "claude"))
        #expect(NoticeAction.request(action: UNNotificationDismissActionIdentifier, info: NoticeAction.info(plain)) == nil)
    }

    @Test func onlyConversationAlertsOfferToOpenOne() {
        let actions = Dictionary(uniqueKeysWithValues: NoticeAction.categories.map { ($0.identifier, $0.actions.map(\.identifier)) })
        #expect(actions[NoticeAction.category(Notice(title: "", body: "", id: "x"))] == ["pause"])
        #expect(actions[NoticeAction.category(Notice(title: "", body: "", id: "x", session: "s"))] == ["conversation", "pause"])
    }
}
