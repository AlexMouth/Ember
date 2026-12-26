import Foundation
import Testing

@testable import Ember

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
