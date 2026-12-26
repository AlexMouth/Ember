import AppKit
import SwiftUI

/// The windows Ember opens: dashboard, settings, updates and welcome.
extension AppDelegate {
    /// Opens the dashboard, on `page` (see `DashState.sel`) or where it was left.
    func showDashboard(page: String? = nil) {
        popover.performClose(nil)
        if let page { dashState.sel = page }
        if dashboard == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: DashboardView(ui: dashState).environmentObject(store).environment(\.locale, Lang.locale)))
            w.title = "Ember"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 900, height: 620))
            w.isReleasedWhenClosed = false
            // Before macOS 26 the page scrolls under the toolbar, which needs the system's backing to stay readable.
            // From macOS 26 that backing covered the top of the floating sidebar; the system's edge blur keeps it readable.
            if #available(macOS 26, *) { w.titlebarAppearsTransparent = true } else { w.titlebarAppearsTransparent = false }
            w.titleVisibility = .hidden
            w.isOpaque = false
            w.backgroundColor = .clear
            w.center()
            w.delegate = self
            dashboard = w
        }
        NSApp.activate(ignoringOtherApps: true)
        dashboard?.makeKeyAndOrderFront(nil)
    }

    /// A conversation over the page of its AI.
    func showConversation(_ s: SessionInfo) {
        showDashboard(page: s.provider)
        dashState.search.close()
        dashState.opened = OpenedSession(id: s.id)
    }

    /// ⌘K: the search over the window, or closes it when it is there.
    func showSearch() {
        if dashState.search.shown, dashboard?.isKeyWindow == true { dashState.search.close(); return }
        showDashboard()
        dashState.export = nil
        dashState.opened = nil
        dashState.search.open(store.quickItems)
    }

    /// Opens what was picked in the search.
    func open(_ item: QuickItem) {
        dashState.search.close()
        switch item.target {
        case .page(let page): dashState.sel = page
        case .project(let key): dashState.show(project: key, records: store.records)
        case .conversation(let id): dashState.opened = OpenedSession(id: id)
        case .setting(let page, let section, let advanced):
            // Shown as with « Tout afficher »: otherwise the page would open without the setting asked for.
            if advanced { UserDefaults.standard.set(true, forKey: SettingsLevel.preference) }
            if let section, !settingsState.openAlerts.contains(section) { settingsState.toggle(section) }
            showSettings(page)
        }
    }

    /// The first-launch tour (see Welcome.swift).
    func showWelcome() {
        popover.performClose(nil)
        if welcome == nil {
            let host = NSHostingController(rootView: WelcomeView { [weak self] open in
                self?.welcome?.close()
                if open { self?.showDashboard() }
            }.environmentObject(store).environment(\.locale, Lang.locale))
            let w = NSWindow(contentViewController: host)
            w.title = tr("Bienvenue dans Ember", "Welcome to Ember")
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            welcome = w
        }
        NSApp.activate(ignoringOtherApps: true)
        welcome?.makeKeyAndOrderFront(nil)
    }

    /// Asked from the app menu: searches at once, and answers in a small window of its own.
    func checkForUpdates() {
        popover.performClose(nil)
        Updater.shared.check()
        if updates == nil {
            let host = NSHostingController(rootView: UpdateCheckView { [weak self] in self?.updates?.close() }.environment(\.locale, Lang.locale))
            host.sizingOptions = .preferredContentSize  // the window follows the answer: one line, or the release notes
            let w = NSWindow(contentViewController: host)
            w.title = tr("Mises à jour", "Updates")
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            updates = w
        }
        NSApp.activate(ignoringOtherApps: true)
        updates?.makeKeyAndOrderFront(nil)
    }

    /// Settings live in a window Ember owns: the popover and dashboard are AppKit-hosted, outside
    /// any SwiftUI scene, where SettingsLink/openSettings do not work reliably.
    func showSettings(_ pane: SettingsPage? = nil) {
        popover.performClose(nil)
        if let pane { settingsState.pane = pane }
        if settings == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(flags: settingsState).environmentObject(store).environment(\.locale, Lang.locale)))
            w.title = tr("Réglages Ember", "Ember Settings")
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.setContentSize(NSSize(width: 880, height: 640))
            w.contentMinSize = NSSize(width: 780, height: 540)
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            settings = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
}

/// A closed menu or window lets go of its views, so that they neither take memory nor keep redrawing
/// in the background. Where they were (page, pane, filters) lives in `dashState` and `settingsState`.
extension AppDelegate: NSPopoverDelegate, NSWindowDelegate {
    func popoverDidClose(_ notification: Notification) {
        guard !popover.isShown else { return }
        popover.contentViewController = nil
    }

    /// The red button on the welcome means "not now, thanks": it does not come back by itself.
    /// Not called when Ember quits, so a welcome cut short is shown again.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === welcome { UserDefaults.standard.set(true, forKey: Welcome.preference) }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        // After AppKit is done closing it; a window opened again meanwhile is kept.
        DispatchQueue.main.async { [weak self] in
            guard let self, !w.isVisible else { return }
            if self.dashboard === w { self.dashboard = nil }
            if self.settings === w { self.settings = nil }
            if self.welcome === w { self.welcome = nil }
            if self.updates === w { self.updates = nil }
            w.delegate = nil
            w.contentViewController = nil
        }
    }
}
