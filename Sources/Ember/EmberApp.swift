import AppKit
import Combine
import SwiftUI
import UserNotifications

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
            // The app menu shows with the Dock icon: ⌘, opens the window Ember owns, not a second one.
            CommandGroup(replacing: .appSettings) {
                Button(tr("Réglages…", "Settings…")) { delegate.showSettings() }.keyboardShortcut(",")
                Button(tr("Rechercher partout…", "Search everywhere…")) { delegate.showSearch() }.keyboardShortcut("k")
            }
        }
    }
}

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
    private let popover = NSPopover()
    private var dashboard: NSWindow?
    private var settings: NSWindow?
    private var welcome: NSWindow?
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
        let windows = [dashboard, settings, welcome].compactMap { $0 }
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
            b.image = Self.flame(level: new.level, remaining: new.gauge, dimmed: new.dimmed, heat: new.heat)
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

    /// 0 = normal, 1 = above 80 % used, 2 = above 95 % used.
    nonisolated static func alertLevel(used: Double?) -> Int {
        guard let u = used else { return 0 }
        return u >= 95 ? 2 : u >= 80 ? 1 : 0
    }

    /// Menu-bar flame. `level` nil = template (follows the menu bar's appearance), otherwise
    /// green / orange / red. `remaining` (0...1) adds a small vertical gauge on the right.
    /// `dimmed` fades the whole icon: it comes from an old reading.
    /// `heat` (0...4, see `MenuBarState.heat`) sizes the flame by today's spend; nil draws the usual flame.
    static func flame(level: Int?, remaining: Double? = nil, dimmed: Bool = false, heat: Int? = nil) -> NSImage? {
        let icon = drawFlame(level: level, remaining: remaining, heat: heat)
        guard let icon, dimmed else { return icon }
        let img = NSImage(size: icon.size, flipped: false) { rect in
            icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.5)
            return true
        }
        img.isTemplate = icon.isTemplate
        img.accessibilityDescription = "Ember"
        return img
    }

    /// Point size of the flame for each heat: embers, calm, usual, busy, unusual.
    static let heatSizes: [CGFloat] = [10, 11.5, 13, 14.5, 16]

    private static func symbol(heat: Int?) -> NSImage? {
        guard let heat else { return NSImage(systemSymbolName: "flame.fill", accessibilityDescription: "Ember") }
        let h = min(max(heat, 0), heatSizes.count - 1)
        // Nothing spent yet: an outline, like embers waiting.
        let img = NSImage(systemSymbolName: h == 0 ? "flame" : "flame.fill", accessibilityDescription: "Ember")
        let size = img?.withSymbolConfiguration(.init(pointSize: heatSizes[h], weight: .regular))
        // Always as wide and tall as the biggest flame, bottom aligned: the text next to it does not move.
        guard let size, let big = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: heatSizes.last!, weight: .regular)) else { return size }
        let box = big.size, s = size.size
        let out = NSImage(size: box, flipped: false) { _ in
            size.draw(in: NSRect(x: (box.width - s.width) / 2, y: 0, width: s.width, height: s.height))
            return true
        }
        out.isTemplate = true
        out.accessibilityDescription = "Ember"
        return out
    }

    private static func drawFlame(level: Int?, remaining: Double?, heat: Int?) -> NSImage? {
        guard let base = symbol(heat: heat) else { return nil }
        let color: NSColor? = level.map { [NSColor.systemGreen, .systemOrange, .systemRed][min(max($0, 0), 2)] }
        let flame = color.map { tinted(base, $0) } ?? base
        guard let remaining else {
            flame.isTemplate = color == nil
            return flame
        }
        let fs = base.size, gw: CGFloat = 4, gap: CGFloat = 3
        let h = max(fs.height, 15)
        let img = NSImage(size: NSSize(width: fs.width + gap + gw, height: h), flipped: false) { _ in
            flame.draw(in: NSRect(x: 0, y: (h - fs.height) / 2, width: fs.width, height: fs.height))
            let ink = color ?? .black
            let track = NSRect(x: fs.width + gap, y: 1, width: gw, height: h - 2)
            ink.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: track, xRadius: gw / 2, yRadius: gw / 2).fill()
            let fill = NSRect(x: track.minX, y: track.minY, width: gw, height: max(gw, track.height * remaining))
            ink.setFill()
            NSBezierPath(roundedRect: fill, xRadius: gw / 2, yRadius: gw / 2).fill()
            return true
        }
        img.isTemplate = color == nil
        img.accessibilityDescription = "Ember"
        return img
    }

    /// `img` painted in `color` (palette colors do not reach an image drawn by hand).
    private static func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        let out = NSImage(size: img.size, flipped: false) { rect in
            img.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        out.isTemplate = false
        out.accessibilityDescription = "Ember"
        return out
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
            w.delegate = nil
            w.contentViewController = nil
        }
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Without this, macOS hides the alerts while a window of Ember is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    /// A click opens the page the alert is about; its buttons pause the alerts or open the conversation.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        if let asked = NoticeAction.request(action: response.actionIdentifier, info: response.notification.request.content.userInfo) {
            Task { @MainActor in
                switch asked {
                case .page(let page): self.showDashboard(page: page)
                case .pause: self.store.pauseAlerts(.hour)
                case .conversation(let id, let page):
                    self.showDashboard(page: page)
                    self.dashState.opened = OpenedSession(id: id)
                }
            }
        }
        done()
    }
}
