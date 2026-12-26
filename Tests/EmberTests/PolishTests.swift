import UserNotifications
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
        // Quit halfway: the first scan is on disk now, the welcome still comes back.
        #expect(Welcome.isDue(defaults: d, hasPastScan: true))
        d.set(true, forKey: Welcome.preference)
        #expect(!Welcome.isDue(defaults: d, hasPastScan: false))

        let old = "welcome-\(UUID().uuidString)"
        let e = try #require(UserDefaults(suiteName: old))
        defer { e.removePersistentDomain(forName: old) }
        #expect(!Welcome.isDue(defaults: e, hasPastScan: true))
        #expect(e.bool(forKey: Welcome.preference))
    }

    /// The first scan can write its file before the app finishes launching: a newcomer must still get the welcome.
    @Test @MainActor func firstScanDoesNotHideTheWelcome() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ember-welcome-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let first = Store(disk: disk, start: false)
        try Data("{}".utf8).write(to: first.lastScan.url)
        #expect(!first.hadPastScan)
        #expect(Store(disk: disk, start: false).hadPastScan)
    }

    @Test func welcomeListsCountedAIsFirst() {
        func ai(_ id: String, _ status: ProviderStatus, installed: Bool = true) -> ProviderInfo {
            ProviderInfo(id: id, name: id, symbol: "sparkles", status: status, paths: [], installed: installed)
        }
        let found = Welcome.found([ai("b", .detectedNoData(reason: "")), ai("gone", .active(records: 3), installed: false), ai("a", .detectedNoData(reason: "")),
                                   ai("small", .active(records: 1)), ai("none", .notInstalled), ai("big", .active(records: 9))]) { $0 == "big" ? 50 : 0 }
        #expect(found.map(\.provider.id) == ["big", "small", "a", "b"])
        #expect(found.map(\.cost) == [50, 0, nil, nil])
    }

    @Test @MainActor func welcomeExamplesFollowTheDay() {
        let days = (0..<AppDelegate.heatSizes.count).map { WelcomeView.example(heat: $0) }
        #expect(days.map(\.heat) == [0, 1, 2, 3, 4])
        #expect(days.map(\.level) == [nil, nil, nil, 1, 2])
        #expect(Set(days.map(\.text)).count == days.count)
        #expect(WelcomeView.example(heat: 99) == days.last)
    }

    @Test func notificationPermission() {
        #expect(NoticeAccess.state(.notDetermined) == .notAsked)
        #expect(NoticeAccess.state(.denied) == .refused)
        #expect(NoticeAccess.state(.authorized) == .allowed)
        #expect(NoticeAccess.state(.provisional) == .allowed)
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
