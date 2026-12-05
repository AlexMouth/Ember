import Foundation

/// The totals of the last scan, kept on disk so that the next launch shows them at once, while the logs
/// are read again. Never used for alerts or the summary for other apps: only the first real scan counts.
struct LastScan: Codable, Equatable {
    /// Raised when the content changes meaning: an older file is then ignored.
    static let format = 1
    var format = LastScan.format
    var records: [UsageRecord]
    var hours: [HourBucket]
    var sessions: [SessionInfo]
    /// Claude only: when each use happened and what it cost.
    var costs: [[Double]]

    init(records: [UsageRecord], hours: [HourBucket], sessions: [SessionInfo], costs: [(ts: Double, cost: Double)]) {
        self.records = records
        self.hours = hours
        self.sessions = sessions
        self.costs = costs.map { [$0.ts, $0.cost] }
    }

    var claudeCosts: [(ts: Double, cost: Double)] { costs.compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }
}

/// `last-scan.json`, next to the scan cache. Written off the main thread, at most every `every` seconds
/// (a lost file only means a launch that waits for the scan), and on quit.
final class LastScanDisk: @unchecked Sendable {
    let url: URL
    private var pending: LastScan?
    private var lastWrite = Date.distantPast
    private let lock = NSLock()
    /// Held during a whole write or erasure, always taken before `lock`.
    private let writeLock = NSLock()

    init(url: URL) { self.url = url }

    func load() -> LastScan? {
        guard let data = try? Data(contentsOf: url),
              let scan = try? JSONDecoder().decode(LastScan.self, from: data), scan.format == LastScan.format else { return nil }
        return scan
    }

    /// Keeps the newest totals for the next write.
    func offer(_ scan: LastScan) { lock.lock(); pending = scan; lock.unlock() }

    /// Writes the newest totals if `every` seconds have passed since the last write. `every: 0` writes now.
    func save(every: TimeInterval = 0) {
        writeLock.lock(); defer { writeLock.unlock() }
        lock.lock()
        guard let scan = pending, Date().timeIntervalSince(lastWrite) >= every else { lock.unlock(); return }
        pending = nil
        lock.unlock()
        do {
            try JSONEncoder().encode(scan).write(to: url, options: .atomic)
            lock.lock(); lastWrite = Date(); lock.unlock()
        } catch {
            lock.lock(); if pending == nil { pending = scan }; lock.unlock()  // tried again next time
        }
    }

    /// Erases the file and what was waiting to be written. Returns false if the file is still there.
    func reset(remove: (URL) throws -> Void) -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        lock.lock(); pending = nil; lock.unlock()
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        do { try remove(url); return true } catch { return false }
    }
}
