import AppKit
import Combine
import SwiftUI
import UserNotifications

/// Owns the menu-bar item (popover anchored right under the icon) and the dashboard window.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The running delegate (NSApp.delegate is SwiftUI's adaptor, not this class).
    private(set) static weak var current: AppDelegate?
    let store = Store(start: !SnapshotMode.on)
    /// Shared with the windows, so that anything can open them on a given page.
    let dashState = DashState(defaults: SnapshotMode.on ? nil : .standard)
    let settingsState = SettingsFlags()
    private var item: NSStatusItem?
    let popover = NSPopover()
    var dashboard: NSWindow?
    var settings: NSWindow?
    var welcome: NSWindow?
    var updates: NSWindow?
    private var shown: MenuBarState?
    private var bag = Set<AnyCancellable>()

    func applicationWillTerminate(_ notification: Notification) {
        store.flushAndWait()
        // Quitting normally right after an update is not a failed start.
        if !SnapshotMode.on { Updater.confirmStart(of: Bundle.main.bundleURL) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.current = self
        // Must be set before launching ends, for a click on an alert that starts Ember. Crashes outside an app.
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            UNUserNotificationCenter.current().setNotificationCategories(NoticeAction.categories)
        }
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        it.button?.target = self
        it.button?.action = #selector(toggle)
        it.button?.imagePosition = .imageLeading
        item = it

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        store.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateLabel(); self?.updateDock() }
        }.store(in: &bag)
        updateLabel()
        updateDock()
        Updater.shared.readFailure()
        Updater.shared.confirmStart { [weak store] in store?.lastRefresh != nil }
        Updater.shared.startAutoCheck()
        HotKey.shared.start { [weak self] in self?.toggle() }
        // ⌘1 to ⌘9 change page. Read by position: French keyboards need Shift to write digits, which SwiftUI's shortcuts miss.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let w = self.dashboard, w.isKeyWindow else { return e }
            if self.searchKey(e, in: w) { return nil }
            guard let page = self.store.sidebar.page(key: e.keyCode, modifiers: e.modifierFlags) else { return e }
            self.dashState.search.close()
            self.dashState.sel = page
            return nil
        }
        if CommandLine.arguments.contains("--open-dashboard") { showDashboard() }
        if CommandLine.arguments.contains("--open-settings") { showSettings() }
        if !SnapshotMode.on, CommandLine.arguments.contains("--welcome") || Welcome.isDue(hasPastScan: store.hadPastScan) { showWelcome() }
    }

    /// The app starts without a Dock icon (LSUIElement), then shows it unless the setting is off.
    nonisolated static func activationPolicy(dockIcon: Bool) -> NSApplication.ActivationPolicy { dockIcon ? .regular : .accessory }

    private func updateDock() {
        let want = Self.activationPolicy(dockIcon: store.dockIcon)
        guard !SnapshotMode.on else { return }
        // Set last, on an icon that is already there.
        defer {
            let badge = store.dockIcon ? store.dockBadgeText : nil
            if NSApp.dockTile.badgeLabel != badge { NSApp.dockTile.badgeLabel = badge }
        }
        guard NSApp.activationPolicy() != want else { return }
        let front = NSApp.keyWindow
        NSApp.setActivationPolicy(want)
        // macOS sends the windows to the back when the icon goes away.
        if let front {
            NSApp.activate(ignoringOtherApps: true)
            front.makeKeyAndOrderFront(nil)
        }
    }

    /// Right click on the Dock icon.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { DockMenu.make(store) }

    /// A click on the Dock icon (or opening Ember again) shows the dashboard, unless a window is already there.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        let windows = [dashboard, settings, updates, welcome].compactMap { $0 }
        if windows.contains(where: \.isVisible) { return true }
        if let small = windows.first(where: \.isMiniaturized) { small.deminiaturize(nil) } else { showDashboard() }
        return false
    }

    /// Called on every store change; only touches what actually changes,
    /// so the menu bar is not redrawn for each published property.
    private func updateLabel() {
        guard let b = item?.button else { return }
        let new = store.menuBar, old = shown
        guard new != old else { return }
        shown = new
        if old == nil || (new.level, new.step, new.heat) != (old?.level, old?.step, old?.heat) || new.dimmed != old?.dimmed {
            b.image = FlameIcon.image(level: new.level, remaining: new.gauge, dimmed: new.dimmed, heat: new.heat)
        }
        if new.description != old?.description {
            b.setAccessibilityLabel(new.description)
            b.toolTip = new.description
        }
        guard new.text != old?.text else { return }
        let t = new.text
        b.attributedTitle = NSAttributedString(string: t.isEmpty ? "" : " " + t,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)])
    }

    @objc private func toggle() {
        guard let b = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        // Built at each opening and dropped at closing: a closed menu holds no views in memory.
        if popover.contentViewController == nil { popover.contentViewController = makeMenu() }
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        if Date().timeIntervalSince(store.lastRefresh ?? .distantPast) > 60 { store.refresh() }
        popover.contentViewController?.view.window?.makeKey()
    }

    private func makeMenu() -> NSViewController {
        let host = NSHostingController(rootView: MenuBarView(
            openDashboard: { [weak self] in self?.showDashboard() },
            openSettings: { [weak self] in self?.showSettings($0) }
        ).environmentObject(store).environment(\.locale, Lang.locale))
        host.sizingOptions = [.preferredContentSize]
        return host
    }

    /// Arrows, Return and Escape while the search is shown. The text field would keep them for itself.
    private func searchKey(_ e: NSEvent, in window: NSWindow) -> Bool {
        let search = dashState.search
        guard search.shown, e.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              // An accent or a character being composed needs these keys.
              (window.firstResponder as? NSTextView)?.hasMarkedText() != true,
              let key = QuickSearchState.key(e.keyCode) else { return false }
        switch key {
        case .up: search.move(-1)
        case .down: search.move(1)
        case .close: search.close()
        case .open: if let item = search.selected { open(item) }
        }
        return true
    }
}
