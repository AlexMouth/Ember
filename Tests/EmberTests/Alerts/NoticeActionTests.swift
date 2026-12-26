import Foundation
import Testing
import UserNotifications

@testable import Ember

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
