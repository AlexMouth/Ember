import Foundation
import Testing

@testable import Ember

@Suite struct PolishTests {
    @Test func heatFollowsTheUsualDay() {
        #expect(MenuBarState.heat(today: 0, usual: 10) == 0)
        #expect(MenuBarState.heat(today: 5, usual: nil) == 2)
        #expect(MenuBarState.heat(today: 2, usual: 10) == 1)
        #expect(MenuBarState.heat(today: 10, usual: 10) == 2)
        #expect(MenuBarState.heat(today: 20, usual: 10) == 3)
        #expect(MenuBarState.heat(today: 40, usual: 10) == 4)
    }

    @Test func onlyHotDaysColorTheFlame() {
        #expect(MenuBarState.heatLevel(0) == nil)
        #expect(MenuBarState.heatLevel(2) == nil)
        #expect(MenuBarState.heatLevel(3) == 1)
        #expect(MenuBarState.heatLevel(4) == 2)
    }

    @Test func noHeatKeepsTheOldLook() {
        let s = MenuBarState.make(mode: "cost", tint: false, gauge: false, provider: "claude", infos: [], cost: "$1")
        #expect(s.heat == nil)
        #expect(s.level == nil)
        let hot = MenuBarState.make(mode: "cost", tint: false, gauge: false, provider: "claude", infos: [], cost: "$1", heat: 4)
        #expect(hot.heat == 4)
        #expect(hot.level == 2)
    }

    @Test func welcomeOnlyForNewUsers() throws {
        let name = "welcome-\(UUID().uuidString)"
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        #expect(Welcome.isDue(defaults: d, hasPastScan: false))
        d.set(true, forKey: Welcome.preference)
        #expect(!Welcome.isDue(defaults: d, hasPastScan: false))

        let old = "welcome-\(UUID().uuidString)"
        let e = try #require(UserDefaults(suiteName: old))
        defer { e.removePersistentDomain(forName: old) }
        #expect(!Welcome.isDue(defaults: e, hasPastScan: true))
        #expect(e.bool(forKey: Welcome.preference))
    }

    @Test func cardsHaveHelp() {
        #expect(CardHelp.text(for: "Heures chères") != nil)
        #expect(CardHelp.text(for: "Costly hours") != nil)
        #expect(CardHelp.text(for: "Compte Claude") != nil)
        #expect(CardHelp.text(for: "Dépense équiv. API · ce mois-ci") != nil)
        #expect(CardHelp.text(for: "Dépense") != CardHelp.text(for: "Dépense équiv. API · ce mois-ci"))
        #expect(CardHelp.text(for: "Une carte inconnue") == nil)
    }

    @Test func newSettingsAreBackedUp() {
        #expect(SettingsBackup.keys.contains("menuLive"))
        #expect(SettingsBackup.keys.contains("dockIcon"))
        #expect(AppDelegate.activationPolicy(dockIcon: true) == .regular)
        #expect(AppDelegate.activationPolicy(dockIcon: false) == .accessory)
        #expect(SettingsBackup.keys.contains(SettingsLevel.preference))
    }
}
