import Foundation
import SwiftUI
import UserNotifications

/// The AIs found on this Mac, and what is hidden or merged.
extension Store {
    // MARK: AIs found on this Mac

    /// Looks for the AIs on this Mac again now, instead of at the next search (every 10 minutes).
    func searchAIs() {
        Discovery.invalidate()
        stale = true
        refresh()
    }

    var aiSeen: [String: Double] {
        get { (try? JSONDecoder().decode([String: Double].self, from: Data(aiFirstSeen.utf8))) ?? [:] }
        set { aiFirstSeen = (try? JSONEncoder().encode(newValue)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    }

    /// Found less than a week ago (the AIs already there before this feature are not new).
    func isNewAI(_ id: String) -> Bool {
        guard let t = aiSeen[id], t > 0 else { return false }
        return Date().timeIntervalSince1970 - t < 7 * 86400
    }

    /// Tells once about each AI that appears on this Mac.
    func checkNewAIs() {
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

    func change(_ edit: (inout Hidden) -> Void) {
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
}
