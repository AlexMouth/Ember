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
    private(set) var all = Scan()
    @Published private(set) var hidden = Hidden.load()
    /// Monthly budgets by project key (see ProjectBudgets.swift).
    @Published var projectBudgets = ProjectBudgetDisk.load()
    /// Monthly budgets by AI id (see ProviderBudgets.swift).
    @Published var providerBudgets = ProviderBudgetDisk.load()
    /// Group of each project, by project key (see ProjectGroups.swift).
    @Published var projectGroups = ProjectGroupDisk.load()
    /// A note written on a day, "yyyy-MM-dd" → text (see DayNotes.swift).
    @Published var dayNotes = DayNoteDisk.load()

    @AppStorage("monthlyBudget") var monthlyBudget: Double = 0
    @AppStorage("liveClaude") var liveClaude = true
    @AppStorage("refreshMinutes") var refreshMinutes = 5
    @AppStorage("lastAlertLevel") private var lastAlertLevel = ""
    @AppStorage("menuMode") var menuMode = "auto"          // auto | quota | cost | icon
    @AppStorage("menuProvider") var menuProvider = "claude"
    @AppStorage("menuTint") var menuTint = true             // flame green / orange / red by quota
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
    @AppStorage("alertedQuotas") private var alertedQuotas = ""
    @AppStorage("budgetForecast") var budgetForecast = true  // warn when the month should end over budget
    @AppStorage("budgetForecastSent") private var budgetForecastSent = ""  // yyyy-MM
    @AppStorage("aiFirstSeen") private var aiFirstSeen = ""  // JSON: AI id → when Ember first found it
    @AppStorage("weekReport") var weekReport = true
    @AppStorage("weekReportSent") var weekReportSent = ""  // Monday of the last week told, yyyy-MM-dd
    @AppStorage("unusualAlert") var unusualAlert = true    // a day far above the usual spend
    @AppStorage("unusualSent") var unusualSent = ""        // last day told, yyyy-MM-dd
    @AppStorage("monthReport") var monthReport = true
    @AppStorage("monthReportSent") var monthReportSent = ""  // last month told, yyyy-MM
    @AppStorage("sessionAlert") var sessionAlert = 20      // dollars in one hour for one conversation, 0 = off
    @AppStorage("sessionAlertSent") var sessionAlertSent = ""  // conversations told, one id a line
    @AppStorage("longAlert") var longAlert = LongConversation.defaultLimit  // thousands of tokens in one conversation, 0 = off
    @AppStorage("longAlertSent") var longAlertSent = ""
    @AppStorage("homeLayout") var homeLayout = ""  // order and hidden cards of the home page, see HomeLayout  // long conversations told, one id a line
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
    private var pricesTried = Date.distantPast

    /// Alerts received, newest first (see `AlertLog`).
    @Published var alertLog: [AlertLogEntry] = []
    let alertLogDisk: AlertLogDisk

    /// Why the last notification could not be shown, nil when it was.
    @Published var noticeProblem: String?

    /// Posts a notification, then says whether macOS took it. Replaced in the tests.
    var post: (Notice, @escaping @MainActor (NoticeResult) -> Void) -> Void = { notice, done in
        Task { @MainActor in done(await Notifier.post(notice)) }
    }
    /// Alerts waiting for macOS's answer, so they are not posted twice. Forgotten after ten minutes
    /// in case it never comes: posted again, an alert replaces itself.
    private var sending: [String: Date] = [:]

    private let cache: FileCache
    /// Each AI's totals from the last refresh, so an AI with nothing new is not computed again.
    let parts = ProviderParts()
    /// The totals shown at launch while the logs are read again.
    let lastScan: LastScanDisk
    private let disk: QuotaDisk
    private var timer: Timer?
    private var clock: Timer?
    private var watcher: FileWatcher?
    private var watched: [String] = []
    private var watchQueued = false
    private var index: [String: QuotaSample] = [:] { didSet { seriesDirty = true } }
    private var seriesDirty = true
    private var seriesCache: [String: [QuotaSample]] = [:]
    private var lastSave = Date.distantPast
    private var unsaved = false
    /// Changed when the history is erased: a save asked before must not bring its readings back.
    private var erasures = 0
    private let started: Bool
    /// Set when the history is erased or prices change during a scan, whose results are then out of date.
    private var rescan = false
    /// What the last full scan was built from. A scan that reads no new file from the same inputs
    /// gives the same result, so its totals, hours and sessions are not computed again.
    private var inputs: ScanInputs?
    /// Forces the next scan to compute everything: at launch, after new prices, an erasure or a new time zone.
    private var stale = true
    private var claudeCosts: [(ts: Double, cost: Double)] = []
    /// Memoised aggregates, dropped whenever `records` changes. Views call these many times per render.
    private var filterCache: [String: [UsageRecord]] = [:]
    /// The cost of each live conversation over the last hour (see `checkSessions`).
    var sessionSeen: [String: [SessionAlert.Seen]] = [:]
    private var byFilter: [UsageFilter: [UsageRecord]] = [:]
    private var costCache: [String: Double] = [:]

    /// `start: false` only loads the history: no scan, no live reading, no timers (for the tests).
    init(disk: QuotaDisk = QuotaDisk(), cache: FileCache? = nil, start: Bool = true) {
        self.disk = disk
        self.cache = cache ?? (start ? FileCache() : FileCache(url: disk.url.deletingLastPathComponent().appendingPathComponent("scan-cache.json")))
        lastScan = LastScanDisk(url: disk.url.deletingLastPathComponent().appendingPathComponent("last-scan.json"))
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

    /// Where the AIs write what Ember reads. A change there starts a refresh; the timer stays as a fallback.
    nonisolated static let watchedFolders = [
        "~/.claude/projects", "~/.config/claude/projects", "~/.codex", "~/.gemini/tmp",
        "~/Library/Application Support/kiro-cli", "~/Library/Application Support/Cursor/User/globalStorage",
    ]

    /// Watches the folders that exist; called again at each tick, for an AI installed since.
    private func watch() {
        guard started, !SnapshotMode.on else { return }
        let folders = Self.watchedFolders.map(expand).filter { exists($0) }
        guard folders != watched else { return }
        watched = folders
        watcher = FileWatcher(folders: folders) { [weak self] in
            Task { @MainActor in self?.filesChanged() }
        }
    }

    /// At most one refresh every 30 s however often the logs are written: an AI at work writes several times a second.
    private func filesChanged() {
        guard !watchQueued else { return }
        watchQueued = true
        let wait = max(0, 30 - Date().timeIntervalSince(lastRefresh ?? .distantPast))
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            while refreshing { try? await Task.sleep(for: .seconds(2)) }  // the change may come after its files were read
            watchQueued = false
            refresh()
        }
    }

    func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Double(max(1, refreshMinutes)) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.watch(); self?.refresh() }
        }
        timer?.tolerance = Double(max(1, refreshMinutes)) * 12  // 20 %: lets macOS coalesce wake-ups
        scheduleClock()  // the age of an old reading depends on the refresh interval
    }

    /// Updates the display when time alone changes it, without waiting for the next refresh.
    private func scheduleClock() {
        clock?.invalidate()
        clock = nil
        guard timer != nil else { return }  // not started yet: `schedule()` calls this again
        let now = Date()
        guard let next = QuotaMath.nextChange(quotas.map(info), estimate: sessionEstimate, now: now) else { return }
        clock = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSince(now) + 1, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.rebuildQuotas(); self?.checkQuotas() }
        }
        clock?.tolerance = 5
    }

    // MARK: refresh

    func refresh() {
        refreshPrices()
        guard started, !refreshing else { return }
        refreshing = true
        let cache = self.cache, parts = self.parts
        let force = stale, before = inputs
        stale = false
        Task.detached(priority: .utility) {
            let all = Discovery.providers()
            let installed = all.map { $0.installed() }
            let slots = ScanSlots(count: all.count)
            DispatchQueue.concurrentPerform(iterations: all.count) { i in
                if let o = all[i].scanIfNeeded(cache: cache) { slots.set(i, o) }
            }
            let scanned = slots.values
            let outputs: [(UsageProvider, ScanOutput)] = scanned.enumerated().compactMap { i, o in o.map { (all[i], $0) } }
            let changed = cache.isDirty
            cache.save(cacheEvery: 600)
            // Besides the cache's own flag, the entry counts catch a reader that does not go through the cache.
            let now = ScanInputs(ids: all.map(\.id), installed: installed, warnings: scanned.map { $0?.warning },
                                 counts: scanned.map { $0?.entries.count ?? -1 },
                                 reasons: all.map { ($0 as? Detected)?.reason })
            let samples = outputs.flatMap { $0.1.quotaSamples }
            if !force, !changed, now == before {
                let outdated = await MainActor.run { self.finish(samples: samples) }
                if !outdated { self.lastScan.save(every: 600); await self.refreshLive() }
                return
            }
            // Only the AIs whose entries changed are priced again; the others keep their totals.
            if force { parts.clear() }
            let built = parts.update(outputs)
            let (recs, hrs) = Store.combine(built)
            let costs = built.first { $0.provider == "claude" }?.costs ?? []
            let keys = Set(recs.map(\.projectKey))
            let names = ProjectNames(keys)
            let sessions = outputs.filter { SessionInfo.providers.contains($0.0.id) }
                .flatMap { parts.sessions($0.0.id, entries: $0.1.entries, names: names, keys: keys) }
                .sorted { ($0.last, $0.id) > ($1.last, $1.id) }
            let infos: [ProviderInfo] = all.enumerated().map { i, p in
                let n = recs.filter { $0.provider == p.id }.count
                let status: ProviderStatus
                if n > 0 { status = .active(records: n) }  // past usage still counts once the AI is uninstalled
                else if !installed[i] { status = .notInstalled }
                else if let d = p as? Detected { status = .detectedNoData(reason: d.reason) }
                else { status = .detectedNoData(reason: tr("Aucune donnée d'usage trouvée.", "No usage data found.")) }
                return ProviderInfo(id: p.id, name: p.name, symbol: p.symbol, status: status, paths: p.paths,
                                    installed: installed[i], warning: scanned[i]?.warning)
            }
            let outdated = await MainActor.run {
                self.finish(samples: samples) {
                    self.claudeCosts = costs  // never filtered: Claude's quota depends on every use
                    self.show(Scan(records: recs, hours: hrs, providers: infos, sessions: sessions))
                    self.inputs = now
                    if !SnapshotMode.on {
                        self.lastScan.offer(LastScan(records: recs, hours: hrs, sessions: sessions, costs: costs))
                    }
                }
            }
            if !outdated { self.lastScan.save(every: 600); await self.refreshLive() }
        }
    }

    /// Ends a scan: shows what it found, unless it is out of date, in which case another one starts.
    /// Returns true when it was out of date.
    private func finish(samples: [QuotaSample], show: () -> Void = {}) -> Bool {
        if rescan {  // started before the erasure or the new prices: start again instead of showing it
            rescan = false; refreshing = false
            refresh()
            return true
        }
        show()
        merge(samples)
        lastRefresh = Date(); refreshing = false
        checkBudget()
        checkProjectBudgets()
        checkProviderBudgets()
        checkQuotas()
        checkWeek()
        checkMonth()
        checkUnusual()
        checkSessions()
        checkLongConversations()
        checkCacheExpiry()
        checkParallel()
        checkRenewal()
        checkEvening()
        checkNewAIs()
        checkRewards()
        return false
    }

    // MARK: AIs found on this Mac

    /// Looks for the AIs on this Mac again now, instead of at the next search (every 10 minutes).
    func searchAIs() {
        Discovery.invalidate()
        stale = true
        refresh()
    }

    private var aiSeen: [String: Double] {
        get { (try? JSONDecoder().decode([String: Double].self, from: Data(aiFirstSeen.utf8))) ?? [:] }
        set { aiFirstSeen = (try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    }

    /// Found less than a week ago (the AIs already there before this feature are not new).
    func isNewAI(_ id: String) -> Bool {
        guard let t = aiSeen[id], t > 0 else { return false }
        return Date().timeIntervalSince1970 - t < 7 * 86400
    }

    /// Tells once about each AI that appears on this Mac.
    private func checkNewAIs() {
        guard !SnapshotMode.on else { return }
        let ids = all.providers.filter(\.installed).map(\.id)
        let (seen, fresh) = Store.newAIs(installed: ids, seen: aiSeen, now: Date().timeIntervalSince1970)
        if seen != aiSeen { aiSeen = seen }
        for id in fresh {
            let name = all.providers.first { $0.id == id }?.name ?? id
            alert(Notice(title: tr("Ember — nouvelle IA trouvée", "Ember — new AI found"),
                         body: tr("\(name) est installée sur ce Mac. Ember la suit désormais.", "\(name) is installed on this Mac. Ember now follows it."),
                         id: "new-ai-" + id, page: id)) {}
        }
    }

    /// The first search only records what is there: nothing is announced as new.
    nonisolated static func newAIs(installed: [String], seen: [String: Double], now: Double) -> (seen: [String: Double], fresh: [String]) {
        var s = seen
        var fresh: [String] = []
        for id in installed where s[id] == nil {
            s[id] = seen.isEmpty ? 0 : now
            if !seen.isEmpty { fresh.append(id) }
        }
        return (s, fresh)
    }

    func show(_ scan: Scan) {
        all = scan
        let seen = scan.without(hidden)
        // A refresh that found nothing new publishes nothing: no redraw, and the computed totals are kept.
        if seen.records != records { records = seen.records }
        if seen.hours != hours { hours = seen.hours }
        if seen.providers != providers { providers = seen.providers }
        if seen.sessions != sessions { sessions = seen.sessions }
    }

    func hide(provider: String, _ on: Bool) {
        change { if on { $0.providers.insert(provider) } else { $0.providers.remove(provider) } }
    }

    func hide(project: String, _ on: Bool) {
        change { if on { $0.projects.insert(project) } else { $0.projects.remove(project) } }
    }

    /// Takes back the settings just restored from a file.
    func settingsRestored() {
        hidden = Hidden.load()
        projectBudgets = ProjectBudgetDisk.load()
        providerBudgets = ProviderBudgetDisk.load()
        projectGroups = ProjectGroupDisk.load()
        dayNotes = DayNoteDisk.load()
        HotKey.shared.start(HotKey.shared.action)
        objectWillChange.send()
        show(all)
        rebuildQuotas()
        checkBudget()
        checkProjectBudgets()
        checkProviderBudgets()
        checkQuotas()
    }

    private func change(_ edit: (inout Hidden) -> Void) {
        var new = hidden
        edit(&new)
        guard new != hidden else { return }
        hidden = new
        new.save()
        show(all)
        rebuildQuotas()
        checkBudget()
        checkProjectBudgets()
        checkProviderBudgets()
        checkQuotas()
    }

    nonisolated static func aggregate(_ outputs: [(UsageProvider, ScanOutput)]) -> ([UsageRecord], [HourBucket]) {
        combine(outputs.map { ProviderPart(provider: $0.0.id, entries: $0.1.entries) })
    }

    /// Gives each record the key and the name of its project, once every project is known.
    nonisolated static func namingProjects(_ records: [UsageRecord]) -> [UsageRecord] {
        let names = ProjectNames(records.map(\.projectKey))
        var out: [String: UsageRecord] = [:]
        for var r in records {
            r.projectKey = names.resolve(r.projectKey, provider: r.provider)
            r.project = names.label(r.projectKey)
            if var old = out[r.id] { old.add(r); r = old }
            out[r.id] = r
        }
        return out.sorted { $0.key < $1.key }.map(\.value)
    }

    // MARK: quota history

    var quotaSamples: [QuotaSample] { Array(index.values) }

    func merge(_ new: [QuotaSample]) {
        var changed = false
        for x in new where index[x.key] == nil { index[x.key] = x; changed = true }
        if changed {
            let cutoff = Date().timeIntervalSince1970 - QuotaSample.kept
            index = index.filter { $0.value.t >= cutoff }
            unsaved = true
        }
        if Date().timeIntervalSince(lastSave) > 600 { flush() }  // also tries a failed write again
        rebuildQuotas()
    }

    /// Current windows: the newest reading of each series whose window has not yet reset.
    func rebuildQuotas() {
        let now = Date().timeIntervalSince1970
        var latest: [String: QuotaSample] = [:]
        for x in index.values where x.resets > now {
            let k = x.provider + "|" + x.label
            if latest[k] == nil || x.t > latest[k]!.t { latest[k] = x }
        }
        quotas = latest.values.filter { !hidden.providers.contains($0.provider) }.map {
            QuotaWindow(provider: $0.provider, label: $0.label, usedPercent: $0.used,
                        resetsAt: Date(timeIntervalSince1970: $0.resets), source: $0.src)
        }.sorted { ($0.provider, $0.windowMinutes, $0.label) < ($1.provider, $1.windowMinutes, $1.label) }
        let hasReading = latest["claude|" + SessionEstimate.label] != nil
        sessionEstimate = hasReading || hidden.providers.contains("claude") ? nil : SessionEstimate.make(samples: Array(index.values), costs: claudeCosts, now: now)
        scheduleClock()
        // After the first scan only: before it, the totals are still empty and would replace the last good summary.
        if started, !SnapshotMode.on, lastRefresh != nil { SummaryWriter.write(makeSummary()) }
    }

    /// What the menu bar shows right now.
    var menuBar: MenuBarState {
        MenuBarState.make(mode: menuMode, tint: menuTint, gauge: menuGauge, provider: providerName(menuProvider),
                          infos: quotas(for: menuProvider).map(info), cost: money(todayCost),
                          heat: menuLive ? MenuBarState.heat(today: todayCost, usual: usualDayCached) : nil)
    }

    /// A usual day, worked out again at most once an hour and after each scan: the menu bar asks on every change.
    private var usualDayCached: Double? {
        let now = Date()
        let key = Day.string(now) + "|\(Int(now.timeIntervalSince1970 / 3600))"
        if let hit = usualCache, hit.key == key { return hit.value }
        let v = usualDay(now: now)
        usualCache = (key, v)
        return v
    }

    /// Writes the quota history, at most every 10 min (and on quit) instead of on every new sample.
    func flush() {
        guard unsaved else { return }
        unsaved = false; lastSave = Date()
        disk.save(Array(index.values)) { [weak self, erasures] saved in
            Task { @MainActor in
                guard let self, self.erasures == erasures else { return }
                guard let saved else { self.unsaved = true; return }
                let recovered = saved.filter { self.index[$0.key] == nil && $0.t >= Date().timeIntervalSince1970 - QuotaSample.kept }
                guard !recovered.isEmpty else { return }
                for x in recovered { self.index[x.key] = x }
                self.rebuildQuotas()
            }
        }
    }

    /// On quit: also waits for a write that had already started.
    func flushAndWait() {
        flush()
        cache.save()
        lastScan.save()
        disk.wait()
    }

    func info(_ q: QuotaWindow) -> QuotaInfo {
        if seriesDirty {
            seriesCache = Dictionary(grouping: index.values) { $0.provider + "|" + $0.label }
            seriesDirty = false
        }
        let r = q.resetsAt?.timeIntervalSince1970 ?? 0
        let s = (seriesCache[q.provider + "|" + q.label] ?? []).filter { abs($0.resets - r) < QuotaMath.resetTolerance }
        // Three missed refreshes, and never less than 30 min (a short sleep or network cut is not worth a warning).
        return QuotaInfo(q: q, samples: s, staleAfter: max(1800, Double(refreshMinutes) * 180))
    }

    func quotas(for provider: String) -> [QuotaWindow] { quotas.filter { $0.provider == provider } }

    // MARK: queries

    /// Re-reads the price files and recomputes every cost.
    func reloadPrices() {
        Pricing.shared.reload()
        pricesChanged()
    }

    private func pricesChanged() {
        costCache.removeAll()
        objectWillChange.send()
        rescan = refreshing  // hourly buckets and sessions carry costs computed at scan time
        stale = true
        refresh()
    }

    /// Asks models.dev for new prices, at most once a day (one hour after a failure) unless `force` is set.
    func refreshPrices(force: Bool = false) {
        guard started, !pricesUpdating, !SnapshotMode.on else { return }
        let checked = Pricing.shared.checked
        if !force {
            guard autoPrices, abs((checked.date ?? .distantPast).timeIntervalSinceNow) > 86_400,
                  Date().timeIntervalSince(pricesTried) > 3600 else { return }
        }
        pricesUpdating = true; pricesTried = Date()
        Task.detached(priority: .utility) {
            let answer = await PriceDownload.fetch(etag: checked.etag)
            let changed = Pricing.shared.apply(answer)
            // The long-request and rerouting rules come from the repository, signed. A failure keeps those in use.
            let rules = await RulesDownload.fetch().map { RulesDownload.apply($0.data, signature: $0.signature) } ?? false
            await MainActor.run {
                self.pricesUpdating = false
                if case .failed(let why) = answer { self.pricesProblem = why } else { self.pricesProblem = nil }
                if rules { self.reloadPrices() } else if changed { self.pricesChanged() }
            }
        }
    }

    func cost(_ r: UsageRecord) -> Double {
        if let c = costCache[r.id] { return c }
        let c = Pricing.shared.cost(r)
        costCache[r.id] = c
        return c
    }

    func filtered(_ range: Range, provider: String? = nil) -> [UsageRecord] {
        filtered(Period(range: range).filter(provider: provider))
    }

    func filtered(_ f: UsageFilter) -> [UsageRecord] {
        if let hit = byFilter[f] { return hit }
        let v = records.filter(f.contains)
        byFilter[f] = v
        return v
    }

    /// Name shown for a project, even when no visible record mentions it any more.
    func projectName(_ key: String) -> String {
        let name = (records.first { $0.projectKey == key } ?? all.records.first { $0.projectKey == key })?.project
            ?? ProjectNames([key]).label(key)
        return name.isEmpty ? "—" : name
    }

    func totalCost(_ rs: [UsageRecord]) -> Double { rs.reduce(0) { $0 + cost($1) } }
    func totalTokens(_ rs: [UsageRecord]) -> Int { rs.reduce(0) { $0 + $1.totalTokens } }

    var monthRecords: [UsageRecord] {
        let prefix = String(Day.string(Date()).prefix(7))
        return memo("m|\(prefix)") { records.filter { $0.day.hasPrefix(prefix) } }
    }
    var monthCost: Double { totalCost(monthRecords) }
    var todayCost: Double {
        let today = Day.string(Date())
        return totalCost(memo("d|\(today)") { records.filter { $0.day == today } })
    }

    func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>,
                   name: KeyPath<UsageRecord, String>? = nil) -> [Breakdown] {
        Store.breakdown(rs, by: key, name: name, cost: cost)
    }

    /// Groups records by a field and totals each group once, sorted by cost, then tokens, then name.
    /// Groups with neither tokens nor cost are left out, unless there is nothing else to show (Kiro).
    nonisolated static func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>,
                                      name: KeyPath<UsageRecord, String>? = nil, cost: (UsageRecord) -> Double) -> [Breakdown] {
        var acc: [String: Breakdown] = [:]
        for r in rs {
            let k = r[keyPath: key]
            var b = acc[k] ?? Breakdown(key: k, name: r[keyPath: name ?? key])
            b.cost += cost(r)
            b.tokens += r.totalTokens
            acc[k] = b
        }
        let used = acc.values.filter { $0.cost > 0 || $0.tokens > 0 }
        return (used.isEmpty ? Array(acc.values) : used).sorted {
            ($0.cost, $0.tokens, $1.name, $1.key) > ($1.cost, $1.tokens, $0.name, $0.key)
        }
    }

    private func dropCaches() {
        filterCache.removeAll(); byFilter.removeAll(); costCache.removeAll(); forecastCache = nil; usualCache = nil
    }

    /// Keys embed the cutoff day, so a cached entry can never outlive midnight.
    private func memo(_ key: String, _ make: () -> [UsageRecord]) -> [UsageRecord] {
        if let hit = filterCache[key] { return hit }
        let v = make()
        filterCache[key] = v
        return v
    }

    var monthProjection: Double { monthForecast.value }

    /// Kept for an hour at most: the part of today still to come changes slowly.
    private var forecastCache: (key: String, value: MonthForecast)?
    private var usualCache: (key: String, value: Double?)?
    var monthForecast: MonthForecast {
        let now = Date()
        let key = Day.string(now) + "|\(Int(now.timeIntervalSince1970 / 3600))"
        if let hit = forecastCache, hit.key == key { return hit.value }
        let v = Forecast.month(spent: monthCost, daily: Forecast.daily(records, cost: cost, now: now), now: now)
        forecastCache = (key, v)
        return v
    }

    /// Linear projection of a month's spend from the time really elapsed, today's hours included.
    /// The first day counts as a full one: a few hours are too short to extrapolate a whole month from.
    nonisolated static func projection(_ spent: Double, now: Date = Date(), calendar cal: Calendar = .current) -> Double {
        guard let month = cal.dateInterval(of: .month, for: now) else { return spent }
        return spent * month.duration / max(now.timeIntervalSince(month.start), 86400)
    }

    /// Spend over the trailing N hours, from hourly buckets (works offline, no account needed).
    func rolling(hours n: Int, provider: String? = nil) -> (tokens: Int, cost: Double) {
        let now = Int(Date().timeIntervalSince1970 / 3600)
        let hs = hours.filter { $0.hour > now - n && (provider == nil || $0.provider == provider) }
        return (hs.reduce(0) { $0 + $1.tokens }, hs.reduce(0) { $0 + $1.cost })
    }

    /// $/hour over the last 3 active-hour window.
    var burnRate: Double { rolling(hours: 3).cost / 3 }

    func providerName(_ id: String) -> String { (providers + all.providers).first { $0.id == id }?.name ?? id }

    // MARK: live Claude quota (read by Claude Code, see LiveClaude.swift)

    /// "Réessayer": asks again without waiting for the next refresh.
    func retryLive() {
        guard !liveRetrying else { return }
        liveRetrying = true
        Task {
            await refreshLive(force: true)
            liveRetrying = false
        }
    }

    func refreshLive(force: Bool = false) async {
        let outcome = liveClaude && !SnapshotMode.on ? await LiveClaude.shared.read(force: force) : nil
        guard let outcome, liveClaude else {  // off, or switched off meanwhile
            liveStatus = ""
            liveProblem = nil
            return
        }
        apply(outcome)
    }

    func apply(_ outcome: LiveClaude.Outcome) {
        switch outcome {
        case .success(let reading):
            liveStatus = "OK"
            liveProblem = nil
            merge(reading.windows.compactMap { w in
                w.resetsAt.map { QuotaSample(provider: w.provider, label: w.label, t: reading.at.timeIntervalSince1970,
                                             used: w.usedPercent, resets: $0.timeIntervalSince1970, src: "live") }
            })
            backfillClaude()
            checkQuotas()
        case .failure(let e):
            liveStatus = e.message
            liveProblem = e.kind
        }
    }

    /// The quota API only reports the current level. To draw the curve of a window that began before
    /// Ember was running, the level is spread over the Claude Code spend recorded since the window opened
    /// (cumulative cost scaled so it ends on the real reading). Runs once per window, before the first real reading.
    func backfillClaude() {
        guard !claudeCosts.isEmpty else { return }
        var added: [QuotaSample] = []
        for label in ["5 h", "7 j"] {
            let real = index.values.filter { $0.provider == "claude" && $0.label == label && $0.src != "reconstitué" && $0.resets > Date().timeIntervalSince1970 }
            guard let first = real.min(by: { $0.t < $1.t }), let last = real.max(by: { $0.t < $1.t }) else { continue }
            let win = Double(QuotaMath.minutes(label)) * 60, start = first.resets - win
            guard !index.values.contains(where: { $0.src == "reconstitué" && $0.label == label && $0.resets == first.resets }) else { continue }
            let inWin = claudeCosts.filter { $0.ts >= start && $0.ts <= last.t }
            let total = inWin.reduce(0) { $0 + $1.cost }
            guard total > 0, last.used > 0 else { continue }
            let step: Double = label == "5 h" ? 300 : 3600
            var t = (start / step).rounded(.up) * step, cum = 0.0, i = 0
            while t < first.t {
                while i < inWin.count, inWin[i].ts <= t { cum += inWin[i].cost; i += 1 }
                added.append(QuotaSample(provider: "claude", label: label, t: t, used: min(100, last.used * cum / total),
                                         resets: first.resets, src: "reconstitué"))
                t += step
            }
        }
        if !added.isEmpty { merge(added) }
    }

    // MARK: budget alert

    private func checkBudget() {
        guard monthlyBudget > 0 else { return }
        let spent = monthCost, budget = monthlyBudget
        let ratio = spent / budget
        let level = ratio >= 1 ? "100" : ratio >= 0.8 ? "80" : ""
        let month = String(Day.string(Date()).prefix(7)), key = month + level
        if budgetForecast, budgetForecastSent != month,
           Store.willExceed(budget, spent: spent, projection: monthProjection, day: Calendar.current.component(.day, from: Date())) {
            alert(Notice(title: tr("Ember — budget menacé", "Ember — budget at risk"),
                         body: tr("Au rythme actuel, le mois finira à \(dollars(monthProjection, digits: 0)) pour un budget de \(dollars(budget, digits: 0)).", "At the current pace, the month will end at \(dollars(monthProjection, digits: 0)) for a budget of \(dollars(budget, digits: 0))."),
                         id: month + "~")) { self.budgetForecastSent = month }
        }
        guard !level.isEmpty, key != lastAlertLevel else { return }
        alert(Notice(title: tr("Ember — budget \(level) %", "Ember — budget \(level)%"), body: tr("Dépense du mois : \(dollars(spent, digits: 2)) sur \(dollars(budget, digits: 0)).", "Spend this month: \(dollars(spent, digits: 2)) of \(dollars(budget, digits: 0))."),
                     id: key)) { self.lastAlertLevel = key }
    }

    /// Not in the first days: one busy day would be enough. Nor once over budget, which has its own alert.
    nonisolated static func willExceed(_ budget: Double, spent: Double, projection: Double, day: Int) -> Bool {
        day >= 5 && spent < budget && projection > budget
    }

    /// Posts a notification and keeps the reason when macOS does not take it.
    func notify(_ notice: Notice, done: @escaping @MainActor (NoticeResult) -> Void = { _ in }) {
        post(notice) { [weak self] result in
            self?.noticeProblem = result.problem
            done(result)
        }
    }

    /// Posts an alert. It counts as sent only once macOS took it: else it is tried again at the next check,
    /// if it still applies.
    func alert(_ notice: Notice, sent: @escaping @MainActor () -> Void) {
        guard !isSending(notice.id) else { return }
        if pausedUntil() != nil {
            if !AlertPause.waits(notice.id) { sent() }  // dropped, not delayed: no pile of old alerts after the pause
            return
        }
        sending[notice.id] = Date()
        notify(notice) { [weak self] result in
            self?.sending[notice.id] = nil
            if result == .sent { sent(); self?.logAlert(notice) }
        }
    }

    private func isSending(_ id: String) -> Bool { sending[id].map { Date().timeIntervalSince($0) < 600 } ?? false }

    /// Sends the quota alerts that are due (see `QuotaAlert`).
    func checkQuotas() {
        let wanted = QuotaAlert.Wanted(threshold: quotaAlert, full: quotaAlertFull, runOut: quotaAlertRunOut, back: quotaAlertBack)
        let isBack = { (id: String) in QuotaAlert.parse(id)?.kind == .back }
        // A hidden agent has no window any more: without this, it would seem available again.
        let known = alerted.filter { id in !(QuotaAlert.parse(id)?.backWindow.map { hidden.providers.contains($0.provider) } ?? false) }
        if known != alerted { alerted = known }
        guard wanted.any || known.contains(where: isBack) else { return }
        let due = QuotaAlert.due(quotas.map(info), sent: known + sending.keys.filter { isSending($0) && !isBack($0) },
                                 wanted: wanted, now: Date())
        alerted = due.sent.filter { known.contains($0) || isBack($0) }
        for a in due.alerts {
            alert(Notice(title: tr("Ember — \(providerName(a.q.provider)) : \(a.q.title)", "Ember — \(providerName(a.q.provider)): \(a.q.title)"), body: Store.text(a),
                         id: a.id, page: a.q.provider)) {
                if a.kind == .back { self.alerted.removeAll { $0 == a.id } } else { self.alerted.append(a.id) }
            }
        }
    }

    nonisolated static func text(_ a: QuotaAlert) -> String {
        switch a.kind {
        case .low: String(format: tr("Il reste %.0f %% de quota. ", "%.0f%% of quota left. "), 100 - a.q.usedPercent) + resetText(a.q.resetsAt)
        case .full: tr("Limite atteinte. ", "Limit reached. ") + resetText(a.q.resetsAt)
        case .back: tr("Le quota est de nouveau disponible.", "The quota is available again.")
        case .runOut: tr("Au rythme actuel, le quota sera épuisé \(a.runsOutAt.map(moment) ?? "avant la fin"). ", "At the current pace, the quota will run out \(a.runsOutAt.map(moment) ?? "before the end"). ") + resetText(a.q.resetsAt)
        }
    }

    /// "vers 14:05", with the weekday unless it is today.
    nonisolated static func moment(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Lang.locale
        f.dateFormat = Lang.french ? (Calendar.current.isDateInToday(d) ? "'vers' HH:mm" : "EEEE 'vers' HH:mm")
            : (Calendar.current.isDateInToday(d) ? "'around' h:mm a" : "EEEE 'around' h:mm a")
        return f.string(from: d)
    }

    private var alerted: [String] {
        get { alertedQuotas.split(separator: ",").map(String.init) }
        set { alertedQuotas = newValue.joined(separator: ",") }
    }

    /// Files erased by `resetHistory()`: the quota history, the scan cache, the usage of deleted logs
    /// and the totals shown at launch.
    /// Only the cache can be rebuilt.
    private var resettableFiles: [URL] { disk.files + cache.files + [lastScan.url] }

    /// Total size on disk of the files `resetHistory()` would erase.
    func resettableBytes() -> Int64 {
        resettableFiles.reduce(0) { sum, f in
            let a = try? FileManager.default.attributesOfItem(atPath: f.path)
            return sum + ((a?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    /// Moves these files to the Trash (so a mistake can be undone from the Finder), then rescans.
    /// Returns false if a file could not be moved.
    @discardableResult
    func resetHistory(remove: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Bool {
        let quotas = disk.reset(remove: remove)
        let ok = [cache.reset(remove: remove), lastScan.reset(remove: remove), quotas.ok].allSatisfy { $0 }
        if quotas.cleared {  // else what is still on disk stays on screen
            unsaved = false
            erasures += 1
            index = [:]
            rebuildQuotas()
        }
        rescan = refreshing
        stale = true
        refresh()
        return ok
    }

    // MARK: export

    /// RFC 4180: a field is quoted when it holds a comma, quote, CR or LF; inner quotes are doubled.
    /// Fields starting with = + - @ are prefixed with ' so spreadsheets don't run them as formulas.
    nonisolated static func csvField(_ v: String) -> String {
        var v = v
        if let f = v.first, "=+-@".contains(f), Double(v) == nil { v = "'" + v }
        guard v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return v }
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    nonisolated static func csvRow(_ fields: [String]) -> String { fields.map(csvField).joined(separator: ",") + "\r\n" }
}

/// What a scan's result depends on besides the files themselves.
struct ScanInputs: Equatable, Sendable {
    var ids: [String]
    var installed: [Bool]
    var warnings: [String?]
    var counts: [Int]
    var reasons: [String?]
}
