import AppKit
import CoreImage
import SwiftUI

/// Diagnostic entry points, triggered from the command line:
///   Ember --dump              prints per-provider totals and exits
///   Ember --live              reads the Claude quota once through Claude Code, prints it and exits
///   Ember --snapshot <dir>    renders the main screens to PNG files and exits
extension EmberApp {
    /// Headless scan for diagnostics: prints per-provider totals and exits.
    static func dump() {
        let cache = FileCache()
        var outs: [(UsageProvider, ScanOutput)] = []
        for p in Discovery.providers() {
            if let o = p.scanIfNeeded(cache: cache) { outs.append((p, o)) }
        }
        cache.save()
        let (recs, _) = Store.aggregate(outs)
        for (p, o) in outs {
            let rs = recs.filter { $0.provider == p.id }
            let cost = rs.reduce(0) { $0 + Pricing.shared.cost($1) }
            print(String(format: "%-16@ entries=%5d records=%4d tokens=%@ cost=$%.2f quotas=%@", p.name as NSString, o.entries.count, rs.count,
                         compact(rs.reduce(0) { $0 + $1.totalTokens }) as NSString, cost,
                         o.quotas.map { "\($0.label):\(Int($0.usedPercent))%" }.joined(separator: ",") as NSString))
        }
    }

    /// Runs one live Claude reading and prints its outcome.
    static func live() async {
        print("claude:", ClaudeCLI.locate() ?? "not found")
        switch await LiveClaude.shared.read() {
        case .success(let reading):
            for w in reading.windows { print("\(w.label): \(Int(w.usedPercent)) % used, resets \(w.resetsAt?.formatted() ?? "—")") }
            if reading.windows.isEmpty { print("OK, no window reported") }
        case .failure(let e): print("failed (\(e.kind)): \(e.message)")
        }
    }

    /// Renders the main screens to PNG files for visual checks without screen-recording permission.
    static func snapshot(dir: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            MainActor.assumeIsolated {
                let store = Store()
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                    MainActor.assumeIsolated {
                        let ui = DashState()
                        @MainActor func save<V: View>(_ v: V, _ name: String, w: CGFloat, dark: Bool = true) {
                            guard SnapshotMode.wants(name) else { return }
                            let r = ImageRenderer(content: v.environmentObject(store).frame(width: w)
                                .emberInk().background(AmbientBackground())
                                .environment(\.colorScheme, dark ? .dark : .light).environment(\.locale, Lang.locale))
                            r.scale = 2
                            // Always plain sRGB, whatever the screen.
                            if let raw = r.cgImage, let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
                               let cg = CIContext().createCGImage(CIImage(cgImage: raw), from: CGRect(x: 0, y: 0, width: raw.width, height: raw.height),
                                                                  format: .RGBA8, colorSpace: sRGB),
                               let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
                                try? png.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
                            }
                        }
                        save(MenuBarView(), "popover-general", w: MenuBarView.width)
                        save(OverviewPage(data: store.filtered(.all), ui: ui).padding(20), "overview", w: 980)
                        save(ProviderPage(id: "claude", data: store.filtered(.all, provider: "claude"), ui: ui).padding(20), "claude", w: 980)
                        save(ProviderPage(id: "codex", data: store.filtered(.all, provider: "codex"), ui: ui).padding(20), "codex", w: 980)
                        save(ProviderPage(id: "mistral", data: store.filtered(.all, provider: "mistral"), ui: ui).padding(20), "mistral", w: 980)
                        for s in SpendStyle.allCases {
                            save(SpendChart(data: store.filtered(.all), ui: ui, stacked: true, styleOverride: s).padding(20), "spend-" + s.rawValue, w: 980)
                        }
                        save(ProviderPage(id: "claude", data: store.filtered(.all, provider: "claude"), ui: ui).padding(20), "claude-light", w: 980, dark: false)
                        save(MenuBarView(), "popover-general-light", w: MenuBarView.width, dark: false)
                        // Native controls (switches, menus, fields) only draw in a window, kept off screen.
                        @MainActor func saveWindow<V: View>(_ v: V, _ name: String, w: CGFloat, h: CGFloat, dark: Bool = true) {
                            guard SnapshotMode.wants(name) else { return }
                            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: w, height: h),
                                                  styleMask: .borderless, backing: .buffered, defer: false)
                            window.isReleasedWhenClosed = false
                            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                            let view = NSHostingView(rootView: v.environmentObject(store).frame(width: w, height: h)
                                .emberInk().background(AmbientBackground()).environment(\.locale, Lang.locale))
                            window.contentView = view
                            window.orderBack(nil)
                            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
                            view.layoutSubtreeIfNeeded()
                            if let b = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                                view.cacheDisplay(in: view.bounds, to: b)
                                try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
                            }
                            window.close()
                        }
                        @MainActor func rankings(_ ui: DashState) -> some View {
                            SplitRow(shares: [1, 1], breakpoint: 700) {
                                Rankings.projects(store, ui, provider: nil, title: tr("Projets", "Projects"))
                                Rankings.models(store, ui, provider: nil, title: tr("Modèles", "Models"))
                            }
                            .padding(20)
                        }
                        // The whole window, one picture a page.
                        for page in ["overview", "claude", "codex", "gemini", "analyses", "compare", "sources"] {
                            for dark in [false, true] {
                                let shown = DashState()
                                shown.sel = page
                                shown.period.range = .month
                                saveWindow(DashboardView(ui: shown), "window-" + page + (dark ? "" : "-light"), w: 1180, h: page == "sources" ? 1000 : 1500, dark: dark)
                            }
                        }
                        for (w, dark) in [(560.0, false), (980.0, false), (980.0, true)] {
                            saveWindow(SpendChart(data: store.filtered(.all), ui: ui, stacked: true, styleOverride: .heatmap).padding(20),
                                       "calendar-\(Int(w))" + (dark ? "" : "-light"), w: w, h: 420, dark: dark)
                        }
                        for p in SettingsPage.allCases {
                            let flags = SettingsFlags()
                            flags.pane = p
                            flags.openAlerts = []
                            for dark in [false, true] {
                                saveWindow(SettingsView(flags: flags), "settings-" + p.rawValue + (dark ? "" : "-light"), w: 900, h: p == .alerts ? 760 : 1200, dark: dark)
                            }
                            guard p == .alerts else { continue }
                            flags.openAlerts = Set(AlertSection.allCases)
                            saveWindow(SettingsView(flags: flags), "settings-alerts-open", w: 880, h: 3600)
                        }
                        for dark in [false, true] {
                            let mode = dark ? "" : "-light"
                            save(AnalysesPage(data: store.filtered(.all), ui: ui).padding(20), "analyses" + mode, w: 980, dark: dark)
                            saveWindow(ComparePage().padding(20), "compare" + mode, w: 980, h: 900, dark: dark)
                            saveWindow(SourcesView(period: ui.period).padding(20), "sources" + mode, w: 980, h: 900, dark: dark)
                            // No model chosen: the projects show their time.
                            for w in [600.0, 980.0] {
                                saveWindow(rankings(ui), "rankings-time-\(Int(w))" + mode, w: w, h: 420, dark: dark)
                            }
                        }
                        for (name, query) in [("", ""), ("-query", "budget")] {
                            let search = QuickSearchState()
                            search.open(store.quickItems)
                            search.query = query
                            saveWindow(QuickSearchView(state: search) { _ in }, "search" + name, w: 900, h: 600, dark: !query.isEmpty)
                        }
                        for step in Welcome.Step.allCases {
                            for dark in [false, true] {
                                saveWindow(WelcomeView(step: step) { _ in }, "welcome-\(step.rawValue)" + (dark ? "" : "-light"),
                                           w: WelcomeView.size.width, h: WelcomeView.size.height, dark: dark)
                            }
                        }
                        for h in 0...4 {
                            let img = FlameIcon.image(level: MenuBarState.heatLevel(h), remaining: nil, dimmed: false, heat: h)
                            if let t = img?.tiffRepresentation, let rep = NSBitmapImageRep(data: t) {
                                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/flame-\(h).png"))
                            }
                        }
                        let filtered = DashState()
                        // The longest project name, and a model it uses.
                        filtered.project = store.records.max { $0.project.count < $1.project.count }?.projectKey
                        filtered.model = store.breakdown(store.records.filter { $0.projectKey == filtered.project }, by: \.model).first?.key
                        filtered.period.range = .custom
                        for (w, dark) in [(600.0, false), (900.0, true)] {
                            saveWindow(FilterBar(ui: filtered, isEmpty: !dark).padding(20), "filters-\(Int(w))", w: w, h: 160, dark: dark)
                            save(rankings(filtered), "rankings-\(Int(w))", w: w, dark: dark)
                        }
                        save(OverviewPage(data: store.filtered(filtered.filter(provider: nil)), ui: filtered).padding(20),
                             "overview-filtered", w: 980)
                        saveWindow(ExportSheet(options: ExportOptions(period: filtered.period, project: filtered.project), close: {}),
                                   "export", w: 480, h: 440)
                        let sessions = SessionListState()
                        saveWindow(SessionHistory(ui: ui, list: sessions).padding(20), "sessions", w: 600, h: 520)
                        Discreet.$forced.withValue(true) {
                            saveWindow(SessionHistory(ui: ui, list: sessions).padding(20), "sessions-discreet", w: 600, h: 520)
                        }
                        if let s = store.sessions.first(where: { $0.title != nil && ($0.curve?.count ?? 0) > 1 }) {
                            saveWindow(SessionCurveView(s: s), "session-curve", w: 412, h: 320)
                        }
                        if let s = store.sessions.filter({ $0.summaries != nil && $0.agents != nil }).max(by: { $0.cost < $1.cost }) {
                            saveWindow(SessionCurveView(s: s), "session-curve-summaries", w: 412, h: 460)
                            Currency.$forced.withValue(Currency(euros: 0.9)) {
                                saveWindow(SessionCurveView(s: s), "session-curve-euros", w: 412, h: 460)
                            }
                        }
                        let url = URL(fileURLWithPath: "/")
                        let updates: [(String, Updater.State)] = [("checking", .checking), ("none", .upToDate), ("found", .available(version: "9.9", url: url)),
                                                                  ("failed", .failed(tr("Pas de connexion.", "No connection.")))]
                        for (name, state) in updates {
                            Updater.shared.state = state
                            saveWindow(UpdateCheckView {}, "update-" + name, w: 400, h: 220)
                        }
                        Updater.shared.state = .idle
                        saveWindow(ToolCostCard(rows: ToolCost.rows(store.sessions)).padding(20), "tools", w: 600, h: 560)
                        sessions.sort = .cost
                        sessions.query = "opus"
                        saveWindow(SessionHistory(ui: ui, list: sessions).padding(20), "sessions-search", w: 600, h: 520, dark: false)
                        sessions.query = "introuvable"
                        saveWindow(SessionHistory(ui: ui, list: sessions).padding(20), "sessions-none", w: 600, h: 260)
                        exit(0)
                    }
                }
            }
        }
    }
}
