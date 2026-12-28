import Foundation
import SwiftUI
import UserNotifications

/// Subscription quotas: their history on disk and the live reading for Claude.
extension Store {
    // MARK: quota history

    var quotaSamples: [QuotaSample] { Array(index.values) }

    func merge(_ new: [QuotaSample]) {
        var changed = false
        let fresh = new.filter { index[$0.key] == nil }
        // A reading that says the same as the last one changes nothing on screen, unless the level was out of
        // date or the curve gets the part it lacked.
        let shows = !fresh.isEmpty && (fresh.contains { $0.src == "reconstitué" } || quotas.contains { info($0).isStale })
        for x in fresh where index[x.key] == nil { index[x.key] = x; changed = true }
        if changed {
            let cutoff = Date().timeIntervalSince1970 - QuotaSample.kept
            index = index.filter { $0.value.t >= cutoff }
            unsaved = true
        }
        if Date().timeIntervalSince(lastSave) > 600 { flush() }  // also tries a failed write again
        rebuildQuotas()
        if shows { redraw() }
    }

    /// Current windows: the newest reading of each series whose window has not yet reset.
    func rebuildQuotas() {
        let now = Date().timeIntervalSince1970
        var latest: [String: QuotaSample] = [:]
        for x in index.values where x.resets > now {
            let k = x.provider + "|" + x.label
            if latest[k] == nil || x.t > latest[k]!.t { latest[k] = x }
        }
        let read = latest.values.filter { !hidden.providers.contains($0.provider) }.map {
            QuotaWindow(provider: $0.provider, label: $0.label, usedPercent: $0.used,
                        resetsAt: Date(timeIntervalSince1970: $0.resets), source: $0.src)
        }.sorted { ($0.provider, $0.windowMinutes, $0.label) < ($1.provider, $1.windowMinutes, $1.label) }
        let hasReading = latest["claude|" + SessionEstimate.label] != nil
        if quotas != read { quotas = read }
        let estimate = hasReading || hidden.providers.contains("claude") ? nil : SessionEstimate.make(samples: Array(index.values), costs: claudeCosts, now: now)
        if sessionEstimate != estimate { sessionEstimate = estimate }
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
    var usualDayCached: Double? {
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
                if self.quotasUnsaved != (saved == nil) { self.quotasUnsaved = saved == nil }
                guard let saved else { self.unsaved = true; return }
                let recovered = saved.filter { self.index[$0.key] == nil && $0.t >= Date().timeIntervalSince1970 - QuotaSample.kept }
                guard !recovered.isEmpty else { return }
                for x in recovered { self.index[x.key] = x }
                self.rebuildQuotas()
                self.redraw()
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
            if !liveStatus.isEmpty { liveStatus = "" }
            if liveProblem != nil { liveProblem = nil }
            return
        }
        apply(outcome)
    }

    func apply(_ outcome: LiveClaude.Outcome) {
        switch outcome {
        case .success(let reading):
            if liveStatus != "OK" { liveStatus = "OK" }
            if liveProblem != nil { liveProblem = nil }
            merge(reading.windows.compactMap { w in
                w.resetsAt.map { QuotaSample(provider: w.provider, label: w.label, t: reading.at.timeIntervalSince1970,
                                             used: w.usedPercent, resets: $0.timeIntervalSince1970, src: "live") }
            })
            backfillClaude()
            checkQuotas()
        case .failure(let e):
            if liveStatus != e.message { liveStatus = e.message }
            if liveProblem != e.kind { liveProblem = e.kind }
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
}
