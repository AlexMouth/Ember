import Foundation
import SQLite3

/// A single usage event, before aggregation.
struct Entry: Codable, Hashable, Sendable {
    var key: String  // dedupe key
    var ts: Double  // unix seconds
    var model: String
    var project: String
    var input: Int
    var output: Int
    var cacheRead: Int
    var cacheWrite: Int
    var estimated: Bool = false
    var session: String? = nil  // conversation id, when the source exposes one
    var cacheWrite1h: Int? = nil  // part of `cacheWrite` kept for one hour, nil when the source does not say
    var dir: String? = nil  // full path of the project, when the source exposes one
    /// Tokens sent in this request, cache included. Nil unless the entry is known to be a single request.
    var prompt: Int? = nil
    /// True when Claude's fast mode was used. Nil otherwise, or when the source does not say.
    var fast: Bool? = nil
    /// Web searches billed apart from the tokens (Claude). Nil when none.
    var searches: Int? = nil
    /// Where the request ran, when it costs more than elsewhere ("us" for Claude). Nil otherwise.
    var region: String? = nil
    /// The requests behind one entry, when the source lists them: each one can be long on its own.
    var steps: [Step]? = nil
    /// The sub-agent that sent it, nil for the conversation itself.
    var agent: String? = nil

    struct Step: Codable, Hashable, Sendable {
        var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, cacheWrite1h = 0
        var prompt: Int { input + cacheRead + cacheWrite }
    }

    /// Which of two copies of the same usage to keep: exact over estimated, then the most complete, then `self`.
    func supersedes(_ other: Entry) -> Bool {
        if estimated != other.estimated { return other.estimated }
        if output != other.output { return output > other.output }
        return detail >= other.detail
    }

    /// The details that change the cost, the first one mattering most.
    private var detail: Int { (cacheWrite1h != nil ? 4 : 0) + (fast == true ? 2 : 0) + (prompt != nil ? 1 : 0) }
}

/// A quota window read from a local file or a live endpoint.
struct QuotaWindow: Codable, Hashable, Identifiable, Sendable {
    var provider: String
    var label: String  // "5 h", "7 j"
    var usedPercent: Double
    var resetsAt: Date?
    var source: String  // "local log" | "live"
    var id: String { provider + label }
}

struct ScanOutput: Sendable {
    var entries: [Entry] = []
    var quotas: [QuotaWindow] = []
    var quotaSamples: [QuotaSample] = []
    /// Title and folder of the conversations, by id.
    var notes: [String: SessionNote] = [:]
    /// What could not be read, shown to the user. The usage read before still counts.
    var warning: String? = nil
}

protocol UsageProvider: Sendable {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
    var paths: [String] { get }
    /// True when the usage of deleted logs is kept: it still counts once the AI is uninstalled.
    var keepsHistory: Bool { get }
    func installed() -> Bool
    func scan(cache: FileCache) -> ScanOutput
}

extension UsageProvider {
    var keepsHistory: Bool { false }
    /// Scans an AI that is installed, or whose past usage is kept.
    func scanIfNeeded(cache: FileCache) -> ScanOutput? { installed() || keepsHistory ? scan(cache: cache) : nil }
}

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
    }
    /// Raised when a parser reads something new: files cached before are parsed again in full.
    static let format = 7

    private var store: [String: CachedFile] = [:]
    /// Something changed since the last `save`.
    private var dirty = false
    /// Changes `save` left for later: the cache file is rewritten at most every `cacheEvery` seconds.
    private var cachePending = false
    private var lastCacheWrite = Date.distantPast
    private let url: URL

    /// Provider, then entry key.
    private typealias History = [String: [String: Entry]]
    private var history: History = [:]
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
        if let d = try? Data(contentsOf: historyURL) { history = Self.decodeHistory(d) ?? [:] }
        if let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([String: CachedFile].self, from: d) {
            store = s
        }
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
        guard let parsed = parse() else {
            return (cached?.entries ?? [], !FileManager.default.fileExists(atPath: path))
        }
        lock.lock()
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
        let parsed = parse(fresh)
        let entries = start > 0 ? merge(cached?.entries ?? [], parsed) : parsed
        let file = CachedFile(sig: sig, entries: entries, offset: consumed, inode: inode,
                              tailHash: Self.tailHash(data, upTo: consumed), format: Self.format)
        lock.lock(); store[path] = file; dirty = true; lock.unlock()
        return entries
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
        var all = Dictionary(live.map { ($0.key, $0) }) { a, b in b.supersedes(a) ? b : a }
        for (key, e) in past where all[key]?.estimated != false { all[key] = all[key].map { e.estimated ? $0 : e } ?? e }
        return Array(all.values)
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

// MARK: - helpers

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

func files(under dir: String, ext: String) -> [String] {
    let root = expand(dir)
    guard let en = FileManager.default.enumerator(atPath: root) else { return [] }
    var out: [String] = []
    for case let f as String in en where f.hasSuffix(ext) { out.append(root + "/" + f) }
    return out
}

/// Returns false when the file cannot be read.
@discardableResult
func readLines(_ path: String, _ body: (Substring) -> Void) -> Bool {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return false }
    forEachLine(in: data, body)
    return true
}

/// Calls `body` for every non-empty LF-separated line of `data`.
func forEachLine(in data: Data, _ body: (Substring) -> Void) {
    var start = data.startIndex
    while start < data.endIndex {
        let end = data[start...].firstIndex(of: 0x0A) ?? data.endIndex
        if end > start { body(Substring(String(decoding: data[start..<end], as: UTF8.self))) }
        start = end < data.endIndex ? data.index(after: end) : end
    }
}

/// A line of a log still as bytes: logs hold hundreds of megabytes, and most lines are dropped after a quick search.
struct RawLine {
    let bytes: UnsafeRawBufferPointer

    /// `body` must not keep the line, which is only valid during the call.
    static func each(in data: Data, _ body: (RawLine) -> Void) {
        data.withUnsafeBytes { all in
            guard let base = all.baseAddress else { return }
            var start = 0
            while start < all.count {
                let end = memchr(base + start, 0x0A, all.count - start).map { UnsafeRawPointer($0) - base } ?? all.count
                if end > start { autoreleasepool { body(RawLine(bytes: UnsafeRawBufferPointer(start: base + start, count: end - start))) } }
                start = end + 1
            }
        }
    }

    func contains(_ text: StaticString) -> Bool {
        memmem(bytes.baseAddress!, bytes.count, text.utf8Start, text.utf8CodeUnitCount) != nil
    }

    var json: [String: Any]? {
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes.baseAddress!), count: bytes.count, deallocator: .none)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Streams the stdout of a process line by line, without holding the whole output in memory.
@discardableResult
func streamLines(_ exe: String, _ args: [String], _ body: (Substring) -> Void) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    let h = pipe.fileHandleForReading
    var pending = Data()
    while true {
        let chunk = h.availableData
        if chunk.isEmpty { break }
        pending.append(chunk)
        guard let last = pending.lastIndex(of: 0x0A) else { continue }
        forEachLine(in: pending[pending.startIndex...last], body)
        pending = Data(pending[pending.index(after: last)...])
    }
    if !pending.isEmpty { forEachLine(in: pending, body) }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

func json(_ line: Substring) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
}

func int(_ v: Any?) -> Int {
    if let i = v as? Int { return i }
    if let d = v as? Double { return Int(d) }
    return 0
}

/// Minimal read-only SQLite wrapper.
enum SQL {
    typealias Query = (sql: String, row: (OpaquePointer) -> Void)

    /// Runs `queries` on `table`, all on the same state of the database. Returns false when any of them did not
    /// read every row: what `row` received is then incomplete. A database without `table` just holds no data.
    static func read(_ path: String, table: String, _ queries: [Query]) -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }  // SQLite allocates it even when opening fails
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return false }
        sqlite3_busy_timeout(db, 500)
        guard sqlite3_exec(db, "begin", nil, nil, nil) == SQLITE_OK else { return false }
        var found = false
        guard run(db, "select 1 from sqlite_master where name = '\(table)'", { _ in found = true }) else { return false }
        return !found || queries.allSatisfy { run(db, $0.sql, $0.row) }
    }

    private static func run(_ db: OpaquePointer, _ sql: String, _ row: (OpaquePointer) -> Void) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return false }
        defer { sqlite3_finalize(st) }
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: row(st)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    static func text(_ st: OpaquePointer, _ i: Int32) -> String {
        sqlite3_column_text(st, i).map { String(cString: $0) } ?? ""
    }
    static func int(_ st: OpaquePointer, _ i: Int32) -> Int { Int(sqlite3_column_int64(st, i)) }
}
