import Foundation
import SwiftUI
import UserNotifications

/// Reading the logs: watching the folders, scanning, showing the result.
extension Store {
    /// Where the AIs write what Ember reads. A change there starts a refresh; the timer stays as a fallback.
    nonisolated static let watchedFolders = [
        "~/.claude/projects", "~/.config/claude/projects", "~/.codex", "~/.gemini/tmp", "~/.vibe/logs/session",
        "~/Library/Application Support/kiro-cli", "~/Library/Application Support/Cursor/User/globalStorage",
    ]

    /// Watches the folders that exist; called again at each tick, for an AI installed since.
    func watch() {
        guard started, !SnapshotMode.on else { return }
        let folders = Self.watchedFolders.map(expand).filter { exists($0) }
        guard folders != watched else { return }
        watched = folders
        watcher = FileWatcher(folders: folders) { [weak self] in
            Task { @MainActor in self?.filesChanged() }
        }
    }

    /// At most one refresh every 30 s however often the logs are written: an AI at work writes several times a second.
    func filesChanged() {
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
    func scheduleClock() {
        clock?.invalidate()
        clock = nil
        guard timer != nil else { return }  // not started yet: `schedule()` calls this again
        let now = Date()
        guard let next = QuotaMath.nextChange(quotas.map(info), estimate: sessionEstimate, now: now) else { return }
        clock = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSince(now) + 1, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.rebuildQuotas(); self?.redraw(); self?.checkQuotas() }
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
                .flatMap { p, o in
                    parts.sessions(p.id, entries: o.entries, names: names, keys: keys, notes: o.notes,
                                   print: built.first { $0.provider == p.id }?.print)
                }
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
    func finish(samples: [QuotaSample], show: () -> Void = {}) -> Bool {
        if rescan {  // started before the erasure or the new prices: start again instead of showing it
            rescan = false; refreshing = false
            refresh()
            return true
        }
        show()
        merge(samples)
        if usageUnsaved != cache.historyUnsaved { usageUnsaved = cache.historyUnsaved }
        lastRefresh = Date(); refreshing = false
        redrawIfOld()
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
}

/// What a scan's result depends on besides the files themselves.
struct ScanInputs: Equatable, Sendable {
    var ids: [String]
    var installed: [Bool]
    var warnings: [String?]
    var counts: [Int]
    var reasons: [String?]
}
