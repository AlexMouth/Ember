import AppKit
import SwiftUI

@main
struct EmberApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        if CommandLine.arguments.contains("--dump") { Self.dump(); exit(0) }
        if CommandLine.arguments.contains("--live") {
            Task.detached { await Self.live(); exit(0) }
            dispatchMain()
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Self.snapshot(dir: CommandLine.arguments[i + 1])
        }
    }

    var body: some Scene {
        // Never shown: every window and the menu-bar item belong to AppDelegate, but SwiftUI wants a scene to build
        // the app's menus. A `Settings` scene here was opened by macOS at each launch.
        MenuBarExtra("Ember", isInserted: .constant(false)) { EmptyView() }
        .commands {
            CommandGroup(after: .appInfo) {
                Button(tr("Rechercher les mises à jour…", "Check for Updates…")) { delegate.checkForUpdates() }
            }
            // The app menu shows with the Dock icon: ⌘, opens the window Ember owns, not a second one.
            CommandGroup(replacing: .appSettings) {
                Button(tr("Réglages…", "Settings…")) { delegate.showSettings() }.keyboardShortcut(",")
                Button(tr("Rechercher partout…", "Search everywhere…")) { delegate.showSearch() }.keyboardShortcut("k")
            }
        }
    }
}
