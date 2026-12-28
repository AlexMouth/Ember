import Foundation

/// Per-file parse cache keyed by path + mtime + size, so rescans only touch changed files.
/// Also keeps the usage of logs deleted since they were read (`usage-history.json`, next to the cache).
/// Thread-safe: providers scan concurrently and share one instance.
final class FileCache: @unchecked Sendable {
    struct CachedFile: Codable {
        var sig: String
        var entries: [Entry]
        // Append-only logs only: bytes already parsed, file identity and a hash of the bytes just before `offset`.
        var offset: Int? = nil
        var inode: UInt64? = nil
        var tailHash: UInt64? = nil
        var format: Int? = nil
        /// Where the parser stood at `offset`, for logs whose lines only make sense after the previous ones.
        var state: Data? = nil
    }
    /// Raised when a parser reads something new: files cached before are parsed again in full.
    static let format = 7

    /// Read from the disk the first time a scan needs it, away from the main thread. Always used under `lock`.
    private lazy var store: [String: CachedFile] = loadStore()
    /// One copy of each folder, project, model or conversation name, which come back in thousands of entries.
    private var pool = StringPool()
    /// Something changed since the last `save`.
    private var dirty = false
    /// Changes `save` left for later: the cache file is rewritten at most every `cacheEvery` seconds.
    private var cachePending = false
    private var lastCacheWrite = Date.distantPast
    private let url: URL

    /// Provider, then entry key.
    private typealias History = [String: [String: Entry]]
    private lazy var history: History = (try? Data(contentsOf: historyURL)).flatMap(Self.decodeHistory) ?? [:]
    private var historyDirty = false
    private var historyFailed = false
    private let historyURL: URL
    private static let unreadablePrefix = "usage-history-illisible-"

    private let lock = NSLock()
    /// Held during a whole write or reset. Always taken before `lock`.
    private let saveLock = NSLock()

    init(url: URL = URL(fileURLWithPath: Paths.support + "/scan-cache.json")) {
        self.url = url
        historyURL = url.deletingLastPathComponent().appendingPathComponent("usage-history.json")
    }

    private func loadStore() -> [String: CachedFile] {
        guard let d = try? Data(contentsOf: url), var s = try? JSONDecoder().decode([String: CachedFile].self, from: d) else { return [:] }
        for k in s.keys {
            pool.share(&s[k]!.entries)
            // Logs read bit by bit are kept in time order (see `ClaudeCode.merge`); older caches were not.
            // Those with a parser state keep their own order, which the state relies on.
            if s[k]!.offset != nil, s[k]!.state == nil { s[k]!.entries.sort(by: Entry.inTime) }
        }
        return s
    }

    static func signature(_ path: String) -> String { signature(FileStat(path)) }

    /// Same text as the one built from `attributesOfItem` before, so existing caches stay valid.
    private static func signature(_ s: FileStat?) -> String { "\(s?.modified ?? 0)|\(s?.size ?? 0)" }

    /// FNV-1a over the (up to) 256 bytes that end at `offset`: detects a file rewritten under the same name.
    static func tailHash(_ data: Data, upTo offset: Int) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in data[data.startIndex + max(0, offset - 256) ..< data.startIndex + offset] {
            h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3
        }
        return h
    }

    /// `parse` returns nil when the file cannot be read. What was read before is then kept, `ok` is false,
    /// and the file is tried again next time. A file deleted meanwhile is not a failure.
    func read(_ path: String, signature sig: String? = nil, parse: () -> [Entry]?) -> (entries: [Entry], ok: Bool) {
        let sig = sig ?? Self.signature(path)  // taken before reading: a change made meanwhile is seen next time
        lock.lock()
        let cached = store[path]
        lock.unlock()
        if let c = cached, c.format == Self.format, c.sig == sig { return (c.entries, true) }
        guard var parsed = parse() else {
            return (cached?.entries ?? [], !FileManager.default.fileExists(atPath: path))
        }
        lock.lock()
        pool.share(&parsed)
        store[path] = CachedFile(sig: sig, entries: parsed, format: Self.format)
        dirty = true
        lock.unlock()
        return (parsed, true)
    }

    /// Same as `read` for a SQLite database, read again only when it or its write-ahead log changes.
    func readDatabase(_ path: String, parse: () -> [Entry]?) -> (entries: [Entry], ok: Bool) {
        guard FileManager.default.fileExists(atPath: path) else { return ([], true) }
        let wal = path + "-wal"
        let size = FileStat(wal)?.size ?? 0
        // Reading a database can create an empty log: it must not count as a change.
        return read(path, signature: Self.signature(path) + (size > 0 ? "|" + Self.signature(wal) : ""), parse: parse)
    }

    /// For append-only logs (JSONL): parses only the bytes added since the last scan and merges them into the
    /// cached entries. The trailing line without a newline is parsed but not consumed, so it is read again next
    /// time; `merge` must therefore tolerate duplicates. A replaced, truncated or rewritten file is parsed in full.
    func appendedEntries(for path: String, parse: (Data) -> [Entry], merge: ([Entry], [Entry]) -> [Entry]) -> [Entry] {
        let attrs = FileStat(path)
        let sig = Self.signature(attrs)
        let inode = attrs?.inode
        lock.lock()
        let cached = store[path]
        lock.unlock()
        let current = cached?.format == Self.format
        if let c = cached, current, c.sig == sig { return c.entries }

        // Unreadable, or deleted since it was listed: what was read before is kept.
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        else { return cached?.entries ?? [] }
        var start = 0
        if let c = cached, current, let off = c.offset, off <= data.count, c.inode == inode, c.tailHash == Self.tailHash(data, upTo: off) {
            start = off
        }
        let fresh = data[(data.startIndex + start)...]
        let consumed = fresh.lastIndex(of: 0x0A).map { $0 - data.startIndex + 1 } ?? start
        var parsed = parse(fresh)
        lock.lock(); pool.share(&parsed); lock.unlock()
        let entries = start > 0 ? merge(cached?.entries ?? [], parsed) : parsed
        let file = CachedFile(sig: sig, entries: entries, offset: consumed, inode: inode,
                              tailHash: Self.tailHash(data, upTo: consumed), format: Self.format)
        lock.lock(); store[path] = file; dirty = true; lock.unlock()
        return entries
    }

    /// Same as `appendedEntries` for a log whose lines depend on the previous ones (running totals): the parser
    /// goes on from the state it left. `parse` gets the complete new lines, the unfinished last one, and what it
    /// returned the last time, nil when the file is read from its start. The state it returns must leave the
    /// unfinished line out: it is read again next time. As in `read`, `ok` is false when the file cannot be read.
    func resumedEntries(for path: String, parse: (_ lines: Data, _ unfinished: Data, _ before: (entries: [Entry], state: Data)?)
                        -> (entries: [Entry], state: Data?)) -> (entries: [Entry], ok: Bool) {
        let attrs = FileStat(path)
        let sig = Self.signature(attrs)
        lock.lock()
        let cached = store[path]
        lock.unlock()
        let current = cached?.format == Self.format
        if let c = cached, current, c.sig == sig { return (c.entries, true) }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
            return (cached?.entries ?? [], !FileManager.default.fileExists(atPath: path))
        }
        var start = 0, before: (entries: [Entry], state: Data)?
        if let c = cached, current, let state = c.state, let off = c.offset, off <= data.count, c.inode == attrs?.inode,
           c.tailHash == Self.tailHash(data, upTo: off) {
            start = off
            before = (c.entries, state)
        }
        let fresh = data[(data.startIndex + start)...]
        let cut = fresh.lastIndex(of: 0x0A).map { $0 + 1 } ?? fresh.startIndex
        let consumed = cut - data.startIndex
        var parsed = parse(fresh[..<cut], fresh[cut...], before)
        lock.lock()
        pool.share(&parsed.entries)
        store[path] = CachedFile(sig: sig, entries: parsed.entries, offset: consumed, inode: attrs?.inode,
                                 tailHash: Self.tailHash(data, upTo: consumed), format: Self.format, state: parsed.state)
        dirty = true
        lock.unlock()
        return (parsed.entries, true)
    }

    /// Drops cached files under `prefix` that no longer exist on disk. Their usage moves to the history.
    func prune(keeping paths: Set<String>, prefix: String, provider: String) {
        let root = prefix.hasSuffix("/") ? prefix : prefix + "/"
        lock.lock(); defer { lock.unlock() }
        for (k, file) in store where k.hasPrefix(root) && !paths.contains(k) {
            for e in file.entries where !e.key.hasPrefix("quota|") {
                if Self.add(e, to: &history[provider, default: [:]]) { historyDirty = true }
            }
            store[k] = nil
            dirty = true
        }
    }

    /// Adds the usage of deleted logs to what the current ones hold, each key counted once. Current logs win,
    /// except that a total estimated from a database gives way to the exact usage read earlier.
    func includingHistory(_ live: [Entry], provider: String) -> [Entry] {
        lock.lock()
        let past = history[provider] ?? [:]
        lock.unlock()
        var all: [Entry] = [], at: [String: Int] = [:]
        all.reserveCapacity(live.count + past.count); at.reserveCapacity(live.count + past.count)
        for e in live {
            if let i = at[e.key] { if e.supersedes(all[i]) { all[i] = e } } else { at[e.key] = all.count; all.append(e) }
        }
        for (key, e) in past {
            if let i = at[key] { if all[i].estimated, !e.estimated { all[i] = e } } else { all.append(e) }
        }
        return all
    }

    /// Returns whether `e` changed anything.
    @discardableResult
    private static func add(_ e: Entry, to entries: inout [String: Entry]) -> Bool {
        if let old = entries[e.key], old == e || !e.supersedes(old) { return false }
        entries[e.key] = e
        return true
    }

    /// The last write of the usage of deleted logs failed. It cannot be rebuilt, unlike the cache.
    var historyUnsaved: Bool { lock.lock(); defer { lock.unlock() }; return historyFailed }

    var isDirty: Bool { lock.lock(); defer { lock.unlock() }; return dirty || historyDirty }
    var count: Int { lock.lock(); defer { lock.unlock() }; return store.count }

    /// Every file `reset` would erase.
    var files: [URL] { [url, historyURL] + FileManager.default.setAside(nextTo: historyURL, prefix: Self.unreadablePrefix) }

    /// Writes what changed; encoding happens outside `lock`. The history goes first: until it is safe on disk,
    /// the cache file still holds the deleted logs. The history is written every time (it cannot be rebuilt);
    /// the cache, only once `cacheEvery` seconds have passed since its last write (a lost cache only costs
    /// a few files read again at the next launch). `cacheEvery: 0` writes everything now, as on quit.
    func save(cacheEvery: TimeInterval = 0) {
        saveLock.lock(); defer { saveLock.unlock() }
        lock.lock()
        let due = Date().timeIntervalSince(lastCacheWrite) >= cacheEvery
        let wantCache = dirty || cachePending
        let newCache = wantCache && due ? store : nil, newHistory = historyDirty ? history : nil
        cachePending = wantCache && !due
        dirty = false
        historyDirty = false
        lock.unlock()
        if let newHistory {
            let saved = saveHistory(newHistory)
            lock.lock(); historyFailed = !saved
            if !saved { historyDirty = true; cachePending = cachePending || newCache != nil }  // retry next refresh
            lock.unlock()
            if !saved { return }
        }
        guard let newCache else { return }
        do {
            try JSONEncoder().encode(newCache).write(to: url, options: .atomic)
            lock.lock(); lastCacheWrite = Date(); lock.unlock()
        } catch {
            lock.lock(); cachePending = true; lock.unlock()  // retry next refresh
        }
    }

    /// Merges with the file first, in case another instance wrote to it. It cannot be rebuilt, so a file that
    /// cannot be read is never overwritten, and one that cannot be decoded is set aside.
    private func saveHistory(_ new: History) -> Bool {
        do {
            var merged: History = [:]
            if FileManager.default.fileExists(atPath: historyURL.path) {
                let data = try Data(contentsOf: historyURL)
                if let old = Self.decodeHistory(data) {
                    merged = old
                } else {
                    try FileManager.default.setAside(historyURL, prefix: Self.unreadablePrefix)
                }
            }
            for (provider, entries) in new {
                for e in entries.values { Self.add(e, to: &merged[provider, default: [:]]) }
            }
            try JSONEncoder().encode(merged.mapValues { Array($0.values) }).write(to: historyURL, options: .atomic)
            lock.lock(); defer { lock.unlock() }
            for (provider, entries) in merged {
                for e in entries.values { Self.add(e, to: &history[provider, default: [:]]) }
            }
            return true
        } catch { return false }
    }

    private static func decodeHistory(_ data: Data) -> History? {
        (try? JSONDecoder().decode([String: [Entry]].self, from: data))?.mapValues { entries in
            var byKey: [String: Entry] = [:]
            for e in entries { add(e, to: &byKey) }
            return byKey
        }
    }

    /// Erases the cache and the history, on disk with `remove` and in memory. What could not be removed
    /// from the disk stays in memory too. Returns false in that case.
    func reset(remove: (URL) throws -> Void) -> Bool {
        saveLock.lock(); defer { saveLock.unlock() }  // a write under way would bring the files back
        lock.lock(); defer { lock.unlock() }
        var ok = true
        for file in files {
            if FileManager.default.fileExists(atPath: file.path) {
                do { try remove(file) } catch { ok = false; continue }
            }
            if file == url { store = [:]; dirty = false; cachePending = false }
            if file == historyURL { history = [:]; historyDirty = false; historyFailed = false }
        }
        return ok
    }
}

/// Gives equal long texts the same copy in memory: lighter, and comparing them is then immediate.
/// Short ones (15 bytes at most) are stored in place by Swift and gain nothing.
struct StringPool {
    private var known: Set<String> = []

    mutating func shared(_ s: String) -> String {
        s.utf8.count <= 15 ? s : known.insert(s).memberAfterInsert
    }

    mutating func share(_ entries: inout [Entry]) {
        for i in entries.indices {
            entries[i].model = shared(entries[i].model)
            entries[i].project = shared(entries[i].project)
            if let s = entries[i].session { entries[i].session = shared(s) }
            if let s = entries[i].dir { entries[i].dir = shared(s) }
            if let s = entries[i].agent { entries[i].agent = shared(s) }
        }
    }
}

/// Date, size and number of a file, without following a link. `attributesOfItem` gives the same values but
/// also reads the extended attributes, about 30 times slower: it was most of a scan with nothing new.
struct FileStat {
    let modified: TimeInterval
    let size: Int
    let inode: UInt64

    init?(_ path: String) {
        var s = stat()
        guard lstat(path, &s) == 0 else { return nil }
        // Through the reference date, as Foundation does: the same rounding, to the last digit.
        modified = Date(timeIntervalSinceReferenceDate: (TimeInterval(s.st_mtimespec.tv_sec) - Date.timeIntervalBetween1970AndReferenceDate)
                        + TimeInterval(s.st_mtimespec.tv_nsec) / 1_000_000_000).timeIntervalSince1970
        size = Int(s.st_size)
        inode = UInt64(s.st_ino)
    }
}
