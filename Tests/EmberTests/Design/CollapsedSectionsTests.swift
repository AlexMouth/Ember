import CoreGraphics
import Foundation
import Testing

@testable import Ember

@Suite struct CollapsedSectionsTests {
    @Test func toggleTwiceGivesBackTheSameChoice() {
        let one = CollapsedSections.toggled("sessions", in: "models")
        #expect(one == "models,sessions")
        #expect(CollapsedSections.toggled("sessions", in: one) == "models")
        #expect(CollapsedSections.toggled("models", in: "models") == "")
    }

    @Test func readsAWholeNameOnly() {
        #expect(CollapsedSections.contains("tools", in: " tools ,, models"))
        #expect(!CollapsedSections.contains("tool", in: "tools"))
        #expect(!CollapsedSections.contains("tools", in: ""))
    }

    @Test func choiceIsPartOfTheSettingsBackup() {
        #expect(SettingsBackup.keys.contains(CollapsedSections.key))
    }
}
