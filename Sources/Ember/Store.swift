import Foundation
import SwiftUI
import UserNotifications

enum Range: String, CaseIterable, Identifiable {
    case today = "Aujourd'hui", week = "7 jours", month = "30 jours", all = "Tout", custom = "Dates…"
    var id: String { rawValue }
    /// Name shown on screen, in the app's language.
    var title: String {
        switch self {
        case .today: tr("Aujourd'hui", "Today"); case .week: tr("7 jours", "7 days"); case .month: tr("30 jours", "30 days")
        case .all: tr("Tout", "All"); case .custom: tr("Dates…", "Dates…")
        }
    }
    /// Name used in the preferences.
    var key: String {
        switch self { case .today: "today"; case .week: "week"; case .month: "month"; case .all: "all"; case .custom: "custom" }
    }
    var days: Int? {
        switch self { case .today: 1; case .week: 7; case .month: 30; case .all, .custom: nil }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var records: [UsageRecord] = [] { didSet { dropCaches() } }
    @Published var hours: [HourBucket] = []
    @Published var quotas: [QuotaWindow] = []
    @Published var providers: [ProviderInfo] = []
    @Published var lastRefresh: Date?
    @Published var refreshing = false
    @Published var liveStatus = ""
    /// Why the live Claude quota cannot be read, nil when it can (or when the reading is off).
    @Published var liveProblem: LiveError.Kind?
    /// A reading asked with "Réessayer" is in progress.
    @Published var liveRetrying = false
    /// Stands in for Claude's 5 h window while no valid reading covers it.
    @Published var sessionEstimate: SessionEstimate?
    /// Claude Code conversations, most recent first.
    @Published var sessions: [SessionInfo] = []
    /// The Claude Code conversation shown in the menu.
    var session: SessionInfo? { sessions.first { $0.provider == "claude" } }
    /// Every conversation still going (a message in the last 10 min), all agents, most recent first.
    var liveSessions: [SessionInfo] { sessions.filter(\.isLive).sorted { $0.last > $1.last } }

    /// What the last scan found. `records`, `hours`, `providers` and `sessions` are its visible part.
    var all = Scan()
    @Published var hidden = Hidden.load()
    /// Monthly budgets by project key (see ProjectBudgets.swift).
    @Published var projectBudgets = ProjectBudgetDisk.load()
    /// Monthly budgets by AI id (see ProviderBudgets.swift).
    @Published var providerBudgets = ProviderBudgetDisk.load()
    /// Group of each project, by project key (see ProjectGroups.swift).
    @Published var projectGroups = ProjectGroupDisk.load()
    /// A note written on a day, "yyyy-MM-dd" → text (see DayNotes.swift).
    @Published var dayNotes = DayNoteDisk.load()

    @AppStorage("monthlyBudget") var monthlyBudget: Double = 0
    @AppStorage(Currency.choiceKey) var currency = "usd"  // usd | eur: only what is shown, see Currency
    @AppStorage(Currency.rateKey) var euroRate = 0.0       // euros for one dollar, typed by the user
    @AppStorage("pinnedSessions") var pinnedSessions = ""  // conversations kept at the top of the history, one id a line
    @AppStorage("liveClaude") var liveClaude = true
    @AppStorage("refreshMinutes") var refreshMinutes = 5
    @AppStorage("lastAlertLevel") var lastAlertLevel = ""
    @AppStorage("menuMode") var menuMode = "auto"          // auto | quota | cost | icon
    @AppStorage("menuProvider") var menuProvider = "claude"
    @AppStorage("menuTint") var menuTint = true             // flame green / orange / red by quota
    @AppStorage("dockIcon") var dockIcon = true             // icon in the Dock, see AppDelegate.updateDock
    @AppStorage(DockBadge.key) var dockBadge = DockBadge.quota.rawValue  // number on that icon, see DockBadge
    @AppStorage("menuLive") var menuLive = true             // flame sized by today's spend, see MenuBarState.heat
    @AppStorage("menuGauge") var menuGauge = false          // small gauge of the remaining quota next to the flame
    // What the popover shows (Settings › Menu bar › Menu content).
    @AppStorage("popQuotas") var popQuotas = true
    @AppStorage("popSessions") var popSessions = true
    @AppStorage("popSpend") var popSpend = true
    @AppStorage("popWeek") var popWeek = true
    @AppStorage("popAgents") var popAgents = true
    @AppStorage("quotaAlert") var quotaAlert = 0            // 0 = off, else % remaining threshold
    @AppStorage("quotaAlertFull") var quotaAlertFull = true  // also notify when a window is exhausted
    @AppStorage("quotaAlertRunOut") var quotaAlertRunOut = false  // the rate so far would use it up before the reset
    @AppStorage("quotaAlertBack") var quotaAlertBack = true  // available again after its limit was reached
    @AppStorage("alertedQuotas") var alertedQuotas = ""
    @AppStorage("budgetForecast") var budgetForecast = true  // warn when the month should end over budget
    @AppStorage("budgetForecastSent") var budgetForecastSent = ""  // yyyy-MM
    @AppStorage("aiFirstSeen") var aiFirstSeen = ""  // JSON: AI id → when Ember first found it
    @AppStorage("weekReport") var weekReport = true
    @AppStorage("weekReportSent") var weekReportSent = ""  // Monday of the last week told, yyyy-MM-dd
    @AppStorage("unusualAlert") var unusualAlert = true    // a day far above the usual spend
    @AppStorage("unusualSent") var unusualSent = ""        // last day told, yyyy-MM-dd
    @AppStorage("monthReport") var monthReport = true
    @AppStorage("monthReportSent") var monthReportSent = ""  // last month told, yyyy-MM
    @AppStorage("sessionAlert") var sessionAlert = 20      // dollars in one hour for one conversation, 0 = off
    @AppStorage("sessionAlertSent") var sessionAlertSent = ""  // conversations told, one id a line
    @AppStorage("longAlert") var longAlert = LongConversation.defaultLimit  // thousands of tokens in one conversation, 0 = off
    @AppStorage("longAlertSent") var longAlertSent = ""  // long conversations told, one id a line
    @AppStorage("homeLayout") var homeLayout = ""  // order and hidden cards of the home page, see HomeLayout
    @AppStorage("cacheAlert") var cacheAlert = true  // the prompt cache of a big conversation has run out
    @AppStorage("cacheAlertSent") var cacheAlertSent = ""  // pauses told, one id a line
    @AppStorage("parallelAlert") var parallelAlert = ParallelRun.defaultCount  // conversations at once, 0 = off
    @AppStorage("parallelAlertSent") var parallelAlertSent = 0.0  // seconds since 1970 of the last one told
    @AppStorage("renewDay") var renewDay = 0  // day of the month the Claude subscription renews, 0 = not set
    @AppStorage("renewSent") var renewSent = ""  // renewal told, yyyy-MM-dd
    @AppStorage("alertsPausedUntil") var alertsPausedUntil = 0.0  // seconds since 1970; alerts are muted before
    @AppStorage("monthGoal") var monthGoal = 0  // % to spend less than last month, 0 = no goal
    @AppStorage("badgesEarned") var badgesEarned = ""  // JSON: badge id → when it was won (0 = before badges existed)
    @AppStorage("eveningReport") var eveningReport = false  // summary of the day, in the evening
    @AppStorage("eveningHour") var eveningHour = 20
    @AppStorage("eveningSent") var eveningSent = ""  // last day told, yyyy-MM-dd
    @AppStorage("subscriptionPrice") var subscriptionPrice = 0.0  // Claude subscription, USD a month, 0 = not set

    @AppStorage("pricesAuto") var autoPrices = true
    @Published var pricesUpdating = false
    /// Why the last price update failed, nil when it did not.
    @Published var pricesProblem: String?
    var pricesTried = Date.distantPast

    /// Alerts received, newest first (see `AlertLog`).
    @Published var alertLog: [AlertLogEntry] = []
    let alertLogDisk: AlertLogDisk
    /// The last write of these files failed. Cleared by the next one that works.
    @Published var alertLogUnsaved = false
    @Published var quotasUnsaved = false
    @Published var usageUnsaved = false
    /// Quota readings or the usage of deleted logs: neither can be rebuilt.
    var historyUnsaved: Bool { quotasUnsaved || usageUnsaved }

    /// Why the last notification could not be shown, nil when it was.
    @Published var noticeProblem: String?

    /// Posts a notification, then says whether macOS took it. Replaced in the tests.
    var post: (Notice, @escaping @MainActor (NoticeResult) -> Void) -> Void = { notice, done in
        Task { @MainActor in done(await Notifier.post(notice)) }
    }
    /// Alerts waiting for macOS's answer, so they are not posted twice. Forgotten after ten minutes
    /// in case it never comes: posted again, an alert replaces itself.
    var sending: [String: Date] = [:]

    let cache: FileCache
    /// Each AI's totals from the last refresh, so an AI with nothing new is not computed again.
    let parts = ProviderParts()
    /// The totals shown at launch while the logs are read again.
    let lastScan: LastScanDisk
    /// Whether Ember had already scanned before this launch. Read first thing: a quick first scan writes
    /// its file before the app finishes launching, and a newcomer would miss the welcome.
    let hadPastScan: Bool
    let disk: QuotaDisk
    var timer: Timer?
    var clock: Timer?
    var watcher: FileWatcher?
    var watched: [String] = []
    var watchQueued = false
    var index: [String: QuotaSample] = [:] { didSet { seriesDirty = true } }
    var seriesDirty = true
    var seriesCache: [String: [QuotaSample]] = [:]
    var lastSave = Date.distantPast
    var unsaved = false
    /// Changed when the history is erased: a save asked before must not bring its readings back.
    var erasures = 0
    let started: Bool
    /// Set when the history is erased or prices change during a scan, whose results are then out of date.
    var rescan = false
    /// What the last full scan was built from. A scan that reads no new file from the same inputs
    /// gives the same result, so its totals, hours and sessions are not computed again.
    var inputs: ScanInputs?
    /// Forces the next scan to compute everything: at launch, after new prices, an erasure or a new time zone.
    var stale = true
    var claudeCosts: [(ts: Double, cost: Double)] = []
    /// Memoised aggregates, dropped whenever `records` changes. Views call these many times per render.
    var filterCache: [String: [UsageRecord]] = [:]
    /// The cost of each live conversation over the last hour (see `checkSessions`).
    var sessionSeen: [String: [SessionAlert.Seen]] = [:]
    var byFilter: [UsageFilter: [UsageRecord]] = [:]
    var costCache: [String: Double] = [:]

    /// `start: false` only loads the history: no scan, no live reading, no timers (for the tests).
    init(disk: QuotaDisk = QuotaDisk(), cache: FileCache? = nil, start: Bool = true) {
        self.disk = disk
        self.cache = cache ?? (start ? FileCache() : FileCache(url: disk.url.deletingLastPathComponent().appendingPathComponent("scan-cache.json")))
        lastScan = LastScanDisk(url: disk.url.deletingLastPathComponent().appendingPathComponent("last-scan.json"))
        hadPastScan = FileManager.default.fileExists(atPath: lastScan.url.path)
        alertLogDisk = AlertLogDisk(url: disk.url.deletingLastPathComponent().appendingPathComponent("alerts.json"))
        alertLog = alertLogDisk.load()
        started = start
        for x in disk.load() { index[x.key] = x }
        guard start else { rebuildQuotas(); return }
        let found = Discovery.providers().map {
            let installed = $0.installed()
            return ProviderInfo(id: $0.id, name: $0.name, symbol: $0.symbol,
                                status: installed ? .detectedNoData(reason: tr("Analyse…", "Scanning…")) : .notInstalled,
                                paths: $0.paths, installed: installed)
        }
        // The last totals at once, instead of an empty window until the logs are read again.
        if !SnapshotMode.on, let last = lastScan.load() {
            let counts = Dictionary(grouping: last.records, by: \.provider).mapValues(\.count)
            claudeCosts = last.claudeCosts
            show(Scan(records: last.records, hours: last.hours,
                      providers: found.map { p in
                          var p = p
                          if let n = counts[p.id] { p.status = .active(records: n) }
                          return p
                      }, sessions: last.sessions))
        } else {
            show(Scan(providers: found))
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Date().timeIntervalSince(self.lastRefresh ?? .distantPast) > 20 else { return }
                self.refresh()
            }
        }
        // Days are local: a new time zone moves usage from one day to another.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stale = true; self?.refresh() }
        }
        // Timers do not run while the Mac sleeps: a window may have ended, or a reading become old, meanwhile.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildQuotas(); self?.checkQuotas(); self?.refresh() }
        }
        rebuildQuotas()
        if !SnapshotMode.on {
            Task.detached(priority: .utility) {
                // Rules downloaded on an earlier day, newer than those of the app.
                let rules = RulesDownload.loadSaved().map { SpecialPrice.store.offer($0) } ?? false
                let history = Pricing.shared.saveHistory()
                if rules || history { await MainActor.run { rules ? self.reloadPrices() : self.pricesChanged() } }
            }
        }
        refresh()
        schedule()
        watch()
    }

    // Kept here because an extension cannot hold them; used by the queries.
    var forecastCache: (key: String, value: MonthForecast)?
    var usualCache: (key: String, value: Double?)?
}
