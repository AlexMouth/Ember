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

    init(provider: String, entries: [Entry], print: EntriesPrint? = nil) {
        self.provider = provider
        self.print = print ?? EntriesPrint(entries)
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
        for e in entries { add(e) }
    }

    /// Only the entries at these places.
    init(_ entries: [Entry], at places: [Int]) {
        for i in places { add(entries[i]) }
    }

    private mutating func add(_ e: Entry) {
        let h = e.hashValue
        count += 1
        sum = sum &+ h
        xor ^= h
    }
}

/// The parts of the last refresh, by AI. Only one refresh runs at a time; the lock is there for safety.
final class ProviderParts: @unchecked Sendable {
    private var parts: [String: ProviderPart] = [:]
    /// Conversations by AI, with the entries, project names and titles they were built from.
    private var sessions: [String: Conversations] = [:]
    private struct Conversations {
        var print: EntriesPrint
        var keys: Set<String>
        var notes: [String: SessionNote]
        var list: [SessionInfo]
        /// The summary of the entries of each conversation, to compute again only those that moved.
        var prints: [String: EntriesPrint]
    }
    private let lock = NSLock()
    /// How many conversations the last `sessions` had to compute (for the tests).
    private(set) var computedSessions = 0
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
            let print = EntriesPrint(o.entries)
            if let old = parts[p.id], old.print == print {
                part = old
            } else {
                part = ProviderPart(provider: p.id, entries: o.entries, print: print)
                computed += 1
            }
            kept[p.id] = part
            return part
        }
        parts = kept
        sessions = sessions.filter { kept[$0.key] != nil }
        return result
    }

    /// The conversations of one AI. Only those whose entries or title changed are computed again,
    /// or all of them when the project names changed. `print`: of these same entries, when already known.
    func sessions(_ provider: String, entries: [Entry], names: ProjectNames, keys: Set<String>,
                  notes: [String: SessionNote] = [:], print: EntriesPrint? = nil) -> [SessionInfo] {
        let print = print ?? EntriesPrint(entries)
        lock.lock()
        let old = sessions[provider].flatMap { $0.keys == keys ? $0 : nil }
        computedSessions = 0
        lock.unlock()
        if let old, old.print == print, old.notes == notes { return old.list }
        let before = Dictionary((old?.list ?? []).map { ($0.id, $0) }) { a, _ in a }
        var prints: [String: EntriesPrint] = [:], fresh = 0
        let list = SessionInfo.all(from: entries, provider: provider, names: names, notes: notes) { id, places in
            let p = EntriesPrint(entries, at: places)
            prints[id] = p
            if let old, old.prints[id] == p, old.notes[id] == notes[id], let same = before[id] { return same }
            fresh += 1
            return nil
        }
        lock.lock()
        sessions[provider] = Conversations(print: print, keys: keys, notes: notes, list: list, prints: prints)
        computedSessions = fresh
        lock.unlock()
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
