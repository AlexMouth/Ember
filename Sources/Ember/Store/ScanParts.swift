import Foundation

/// What one AI's usage adds up to. Kept between refreshes, so an AI whose logs did not change is not
/// priced again: only the AIs that wrote something are computed, then everything is put together.
struct ProviderPart: Sendable {
    var provider: String
    /// Sums up the entries this part was built from.
    var print: EntriesPrint
    /// By record id, projects not named yet.
    var records: [String: UsageRecord] = [:]
    /// By provider, hour, model and project, projects not named yet.
    var hours: [String: HourBucket] = [:]
    /// Claude only: the cost of each use, oldest first (Claude's quota depends on every use).
    var costs: [(ts: Double, cost: Double)] = []

    init(provider: String, entries: [Entry]) {
        self.provider = provider
        print = EntriesPrint(entries)
        for e in entries {
            let one = UsageRecord(e, provider: provider)
            if records[one.id] != nil { records[one.id]!.add(one) } else { records[one.id] = one }
            let k = "\(provider)|\(Int(e.ts / 3600))|\(one.model)|\(one.projectKey)"
            var b = hours[k] ?? HourBucket(provider: provider, hour: Int(e.ts / 3600), tokens: 0, cost: 0,
                                           projectKey: one.projectKey, model: one.model)
            b.tokens += one.totalTokens
            let cost = Pricing.shared.cost(one)
            b.cost += cost
            hours[k] = b
            if provider == "claude" { costs.append((e.ts, cost)) }
        }
        costs.sort { $0.ts < $1.ts }
    }
}

/// A short summary of a list of entries, whatever their order: two lists with the same summary are taken
/// as the same. Every field of every entry counts, so a changed entry changes it.
struct EntriesPrint: Equatable, Sendable {
    var count = 0
    var sum = 0
    var xor = 0

    init(_ entries: [Entry]) {
        count = entries.count
        for e in entries {
            let h = e.hashValue
            sum = sum &+ h
            xor ^= h
        }
    }
}

/// The parts of the last refresh, by AI. Only one refresh runs at a time; the lock is there for safety.
final class ProviderParts: @unchecked Sendable {
    private var parts: [String: ProviderPart] = [:]
    /// Conversations by AI, with the entries, project names and titles they were built from.
    private var sessions: [String: (print: EntriesPrint, keys: Set<String>, notes: [String: SessionNote], list: [SessionInfo])] = [:]
    private let lock = NSLock()
    /// How many parts the last `update` had to compute (for the tests).
    private(set) var computed = 0

    /// Forgets everything: the next refresh computes every AI (new prices, erased history, new time zone).
    func clear() {
        lock.lock(); parts = [:]; sessions = [:]; lock.unlock()
    }

    /// The part of each AI, computed again only for the AIs whose entries changed. AIs no longer scanned are dropped.
    func update(_ outputs: [(UsageProvider, ScanOutput)]) -> [ProviderPart] {
        lock.lock(); defer { lock.unlock() }
        computed = 0
        var kept: [String: ProviderPart] = [:]
        let result = outputs.map { p, o -> ProviderPart in
            let part: ProviderPart
            if let old = parts[p.id], old.print == EntriesPrint(o.entries) {
                part = old
            } else {
                part = ProviderPart(provider: p.id, entries: o.entries)
                computed += 1
            }
            kept[p.id] = part
            return part
        }
        parts = kept
        sessions = sessions.filter { kept[$0.key] != nil }
        return result
    }

    /// The conversations of one AI, computed again only when its entries, its titles or the project names changed.
    func sessions(_ provider: String, entries: [Entry], names: ProjectNames, keys: Set<String>,
                  notes: [String: SessionNote] = [:]) -> [SessionInfo] {
        let print = EntriesPrint(entries)
        lock.lock()
        if let old = sessions[provider], old.print == print, old.keys == keys, old.notes == notes { lock.unlock(); return old.list }
        lock.unlock()
        let list = SessionInfo.all(from: entries, provider: provider, names: names, notes: notes)
        lock.lock(); sessions[provider] = (print, keys, notes, list); lock.unlock()
        return list
    }
}

extension Store {
    /// Puts the parts of every AI together, then names the projects, which depends on all of them.
    nonisolated static func combine(_ parts: [ProviderPart]) -> ([UsageRecord], [HourBucket]) {
        var recs: [UsageRecord] = []
        var hrs: [HourBucket] = []
        for p in parts {
            recs.append(contentsOf: p.records.values)
            hrs.append(contentsOf: p.hours.values)
        }
        let names = ProjectNames(recs.map(\.projectKey))
        let hours = hrs.map { b in
            var b = b
            b.projectKey = names.resolve(b.projectKey, provider: b.provider)
            return b
        }.sorted { ($0.provider, $0.hour, $0.model, $0.projectKey) < ($1.provider, $1.hour, $1.model, $1.projectKey) }
        // Always in the same order, so that a scan with nothing new compares equal to the last one.
        return (Store.namingProjects(recs), hours)
    }
}
