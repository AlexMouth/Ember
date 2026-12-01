import Foundation
import SwiftUI
import UserNotifications

enum Range: String, CaseIterable, Identifiable {
    case today = "Aujourd'hui", week = "7 jours", month = "30 jours", all = "Tout"
    var id: String { rawValue }
    var days: Int? {
        switch self { case .today: 1; case .week: 7; case .month: 30; case .all: nil }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var records: [UsageRecord] = [] { didSet { filterCache.removeAll(); costCache.removeAll() } }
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
    @Published var session: SessionInfo?

    @AppStorage("monthlyBudget") var monthlyBudget: Double = 0
    @AppStorage("liveClaude") var liveClaude = true
    @AppStorage("refreshMinutes") var refreshMinutes = 5
    @AppStorage("lastAlertLevel") private var lastAlertLevel = ""
    @AppStorage("menuMode") var menuMode = "auto"          // auto | quota | cost | icon
    @AppStorage("menuProvider") var menuProvider = "claude"
    @AppStorage("menuTint") var menuTint = true             // flame green / orange / red by quota
    @AppStorage("menuGauge") var menuGauge = false          // small gauge of the remaining quota next to the flame
    @AppStorage("quotaAlert") var quotaAlert = 0            // 0 = off, else % remaining threshold
    @AppStorage("quotaAlertFull") var quotaAlertFull = true  // also notify when a window is exhausted
    @AppStorage("alertedQuotas") private var alertedQuotas = ""

    /// Posts a notification (title, body, id). Replaced in the tests.
    var post: (String, String, String) -> Void = { title, body, id in
        guard Bundle.main.bundleIdentifier != nil else { return }
        Notifier.post(title: title, body: body, id: id)
    }

    private let cache = FileCache()
    private let disk: QuotaDisk
    private var timer: Timer?
    private var clock: Timer?
    private var index: [String: QuotaSample] = [:] { didSet { seriesDirty = true } }
    private var seriesDirty = true
    private var seriesCache: [String: [QuotaSample]] = [:]
    private var lastSave = Date.distantPast
    private var unsaved = false
    /// Set when the history is erased during a scan, whose results are then out of date.
    private var rescan = false
    private var claudeCosts: [(ts: Double, cost: Double)] = []
    /// Memoised aggregates, dropped whenever `records` changes. Views call these many times per render.
    private var filterCache: [String: [UsageRecord]] = [:]
    private var costCache: [String: Double] = [:]

    /// `start: false` only loads the history: no scan, no live reading, no timers (for the tests).
    init(disk: QuotaDisk = QuotaDisk(), start: Bool = true) {
        self.disk = disk
        for x in disk.load() { index[x.key] = x }
        guard start else { rebuildQuotas(); return }
        providers = Discovery.providers().map {
            let installed = $0.installed()
            return ProviderInfo(id: $0.id, name: $0.name, symbol: $0.symbol,
                                status: installed ? .detectedNoData(reason: "Analyse…") : .notInstalled,
                                paths: $0.paths, installed: installed)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Date().timeIntervalSince(self.lastRefresh ?? .distantPast) > 20 else { return }
                self.refresh()
            }
        }
        // Timers do not run while the Mac sleeps: a window may have ended, or a reading become old, meanwhile.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildQuotas() }
        }
        rebuildQuotas()
        refresh()
        schedule()
    }

    func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Double(max(1, refreshMinutes)) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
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
            Task { @MainActor in self?.rebuildQuotas() }
        }
        clock?.tolerance = 5
    }

    // MARK: refresh

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let cache = self.cache
        Task.detached(priority: .utility) {
            let all = Discovery.providers()
            let installed = all.map { $0.installed() }
            let slots = ScanSlots(count: all.count)
            DispatchQueue.concurrentPerform(iterations: all.count) { i in
                if let o = all[i].scanIfNeeded(cache: cache) { slots.set(i, o) }
            }
            let outputs: [(UsageProvider, ScanOutput)] = slots.values.enumerated().compactMap { i, o in o.map { (all[i], $0) } }
            cache.save()
            let (recs, hrs) = Store.aggregate(outputs)
            let samples = outputs.flatMap { $0.1.quotaSamples }
            let costs: [(ts: Double, cost: Double)] = outputs.filter { $0.0.id == "claude" }.flatMap { $0.1.entries }
                .map { e in (e.ts, Pricing.shared.cost(UsageRecord(e, provider: "claude"))) }
                .sorted { $0.0 < $1.0 }
            let session = SessionInfo.latest(from: outputs.filter { $0.0.id == "claude" }.flatMap { $0.1.entries })
            let infos: [ProviderInfo] = all.enumerated().map { i, p in
                let n = recs.filter { $0.provider == p.id }.count
                let status: ProviderStatus
                if n > 0 { status = .active(records: n) }  // past usage still counts once the AI is uninstalled
                else if !installed[i] { status = .notInstalled }
                else if let d = p as? Detected { status = .detectedNoData(reason: d.reason) }
                else { status = .detectedNoData(reason: "Aucune donnée d'usage trouvée.") }
                return ProviderInfo(id: p.id, name: p.name, symbol: p.symbol, status: status, paths: p.paths, installed: installed[i])
            }
            let erased = await MainActor.run {
                if self.rescan {  // read before the history was erased: start again instead of showing it
                    self.rescan = false; self.refreshing = false
                    self.refresh()
                    return true
                }
                self.records = recs; self.hours = hrs; self.providers = infos; self.claudeCosts = costs; self.session = session
                self.merge(samples)
                self.lastRefresh = Date(); self.refreshing = false
                self.checkBudget()
                self.checkQuotas()
                return false
            }
            if !erased { await self.refreshLive() }
        }
    }

    nonisolated static func aggregate(_ outputs: [(UsageProvider, ScanOutput)]) -> ([UsageRecord], [HourBucket]) {
        var recs: [String: UsageRecord] = [:]
        var hrs: [String: HourBucket] = [:]
        for (p, o) in outputs {
            for e in o.entries {
                let date = Date(timeIntervalSince1970: e.ts)
                var r = UsageRecord(e, provider: p.id, day: Day.string(date))
                if var old = recs[r.id] { old.add(r); r = old }
                recs[r.id] = r
                let h = Int(e.ts / 3600)
                let k = "\(p.id)|\(h)"
                var b = hrs[k] ?? HourBucket(provider: p.id, hour: h, tokens: 0, cost: 0)
                b.tokens += e.input + e.output + e.cacheRead + e.cacheWrite
                b.cost += Pricing.shared.cost(UsageRecord(e, provider: p.id))
                hrs[k] = b
            }
        }
        return (Array(recs.values), Array(hrs.values))
    }

    // MARK: quota history

    func merge(_ new: [QuotaSample]) {
        var changed = false
        for x in new where index[x.key] == nil { index[x.key] = x; changed = true }
        if changed {
            let cutoff = Date().timeIntervalSince1970 - 35 * 86400
            index = index.filter { $0.value.t >= cutoff }
            unsaved = true
            if Date().timeIntervalSince(lastSave) > 600 { flush() }
        }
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
        quotas = latest.values.map {
            QuotaWindow(provider: $0.provider, label: $0.label, usedPercent: $0.used,
                        resetsAt: Date(timeIntervalSince1970: $0.resets), source: $0.src)
        }.sorted { ($0.provider, $0.windowMinutes) < ($1.provider, $1.windowMinutes) }
        let hasReading = quotas.contains { $0.provider == "claude" && $0.label == SessionEstimate.label }
        sessionEstimate = hasReading ? nil : SessionEstimate.make(samples: Array(index.values), costs: claudeCosts, now: now)
        scheduleClock()
    }

    /// What the menu bar shows right now.
    var menuBar: MenuBarState {
        MenuBarState.make(mode: menuMode, tint: menuTint, gauge: menuGauge, provider: providerName(menuProvider),
                          infos: quotas(for: menuProvider).map(info), cost: money(todayCost))
    }

    /// Writes the quota history, at most every 10 min (and on quit) instead of on every new sample.
    func flush() {
        guard unsaved else { return }
        unsaved = false; lastSave = Date()
        disk.save(Array(index.values))
    }

    /// On quit: also waits for a write that had already started.
    func flushAndWait() {
        flush()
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
        costCache.removeAll()
        objectWillChange.send()
        refresh()  // hourly buckets and the live session carry costs computed at scan time
    }

    func cost(_ r: UsageRecord) -> Double {
        if let c = costCache[r.id] { return c }
        let c = Pricing.shared.cost(r)
        costCache[r.id] = c
        return c
    }

    func filtered(_ range: Range, provider: String? = nil) -> [UsageRecord] {
        let cutoff = range.days.map { Day.string(Calendar.current.date(byAdding: .day, value: -($0 - 1), to: Date())!) }
        return memo("r|\(cutoff ?? "*")|\(provider ?? "*")") {
            records.filter { r in (cutoff == nil || r.day >= cutoff!) && (provider == nil || r.provider == provider) }
        }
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

    func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>) -> [Breakdown] {
        Store.breakdown(rs, by: key, cost: cost)
    }

    /// Groups records by a field and totals each group once, sorted by cost, then tokens, then name.
    /// Groups with neither tokens nor cost are left out, unless there is nothing else to show (Kiro).
    nonisolated static func breakdown(_ rs: [UsageRecord], by key: KeyPath<UsageRecord, String>,
                                      cost: (UsageRecord) -> Double) -> [Breakdown] {
        var acc: [String: Breakdown] = [:]
        for r in rs {
            let k = r[keyPath: key]
            var b = acc[k] ?? Breakdown(name: k)
            b.cost += cost(r)
            b.tokens += r.totalTokens
            acc[k] = b
        }
        let used = acc.values.filter { $0.cost > 0 || $0.tokens > 0 }
        return (used.isEmpty ? Array(acc.values) : used).sorted { ($0.cost, $0.tokens, $1.name) > ($1.cost, $1.tokens, $0.name) }
    }

    /// Keys embed the cutoff day, so a cached entry can never outlive midnight.
    private func memo(_ key: String, _ make: () -> [UsageRecord]) -> [UsageRecord] {
        if let hit = filterCache[key] { return hit }
        let v = make()
        filterCache[key] = v
        return v
    }

    var monthProjection: Double { Store.projection(monthCost) }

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

    func providerName(_ id: String) -> String { providers.first { $0.id == id }?.name ?? id }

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
        let outcome = liveClaude ? await LiveClaude.shared.read(force: force) : nil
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
        let key = String(Day.string(Date()).prefix(7)) + level
        guard !level.isEmpty, key != lastAlertLevel else { return }
        lastAlertLevel = key
        notify("Ember — budget \(level) %", String(format: "Dépense du mois : $%.2f sur $%.0f.", spent, budget), id: key)
    }

    /// Posts a local notification. Authorization is requested once per launch, not on every alert.
    func notify(_ title: String, _ body: String, id: String) { post(title, body, id) }

    /// One notification per quota window, the first time it drops under the chosen threshold, and one at its limit.
    private func checkQuotas() {
        guard quotaAlert > 0 || quotaAlertFull else { return }
        let due = QuotaAlert.due(quotas, sent: alertedQuotas.split(separator: ",").map(String.init),
                                 threshold: quotaAlert, full: quotaAlertFull, now: Date())
        alertedQuotas = due.sent.joined(separator: ",")
        for a in due.alerts {
            let body = a.exhausted ? "Limite atteinte." : String(format: "Il reste %.0f %% de quota.", 100 - a.q.usedPercent)
            notify("Ember — \(providerName(a.q.provider)) : \(a.q.title)", body + " " + resetText(a.q.resetsAt), id: a.id)
        }
    }

    /// Files erased by `resetHistory()`: the quota history, the scan cache and the usage of deleted logs.
    /// Only the cache can be rebuilt.
    private var resettableFiles: [URL] { [Self.quotaHistory] + cache.files }
    private static let quotaHistory = URL(fileURLWithPath: Paths.support + "/quota-history.json")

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
    func resetHistory() -> Bool {
        let trash = { (url: URL) in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        // A write still pending would bring the old history back.
        unsaved = false
        disk.wait()
        var ok = cache.reset(remove: trash)
        if FileManager.default.fileExists(atPath: Self.quotaHistory.path) {
            do { try trash(Self.quotaHistory) } catch { ok = false }
        }
        index = [:]
        rebuildQuotas()
        rescan = refreshing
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

    /// Writes every record to a CSV file and returns its URL.
    func exportCSV(to dir: URL = FileManager.default.temporaryDirectory) throws -> URL {
        var s = Store.csvRow(["day", "provider", "model", "project", "input", "output", "cache_read", "cache_write",
                              "messages", "cost_usd", "estimated"])
        for r in records.sorted(by: { $0.day < $1.day }) {
            s += Store.csvRow([r.day, r.provider, r.model, r.project, String(r.input), String(r.output),
                               String(r.cacheRead), String(r.cacheWrite), String(r.messages),
                               String(format: "%.4f", cost(r)), String(r.estimated)])
        }
        let url = dir.appendingPathComponent("ember-export.csv")
        try s.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Exports, then shows the file in the Finder, or says why it could not be written.
    func exportAndReveal() {
        do {
            NSWorkspace.shared.activateFileViewerSelecting([try exportCSV()])
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "L'export CSV a échoué"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

// MARK: - Notifications

/// Asks for notification permission once, then posts. Thread-safe.
enum Notifier {
    nonisolated(unsafe) private static var state: Bool?  // nil = not asked yet
    nonisolated(unsafe) private static var pending: [UNNotificationRequest] = []
    private static let lock = NSLock()

    static func post(title: String, body: String, id: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body
        let req = UNNotificationRequest(identifier: id, content: c, trigger: nil)
        lock.lock()
        switch state {
        case .some(true): lock.unlock(); UNUserNotificationCenter.current().add(req)
        case .some(false): lock.unlock()
        case .none:
            let first = pending.isEmpty
            pending.append(req)
            lock.unlock()
            guard first else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
                lock.lock(); state = ok; let queued = pending; pending = []; lock.unlock()
                if ok { queued.forEach { UNUserNotificationCenter.current().add($0) } }
            }
        }
    }
}

/// Results of a concurrent scan, one slot per provider, in provider order.
struct Breakdown: Hashable {
    var name: String
    var cost: Double = 0
    var tokens: Int = 0
}

final class ScanSlots: @unchecked Sendable {
    private var slots: [ScanOutput?]
    private let lock = NSLock()
    init(count: Int) { slots = Array(repeating: nil, count: count) }
    func set(_ i: Int, _ o: ScanOutput) { lock.lock(); slots[i] = o; lock.unlock() }
    var values: [ScanOutput?] { lock.lock(); defer { lock.unlock() }; return slots }
}
