import Foundation

/// The quota history file. Writes happen in the background, one at a time and in order:
/// an older version can never replace a newer one. The readings cannot be rebuilt, so a file that cannot be
/// read is never overwritten, and one that cannot be decoded is set aside.
final class QuotaDisk: Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "ember.quota-history", qos: .utility)
    private static let unreadablePrefix = "quota-history-illisible-"

    init(url: URL = URL(fileURLWithPath: Paths.support + "/quota-history.json")) { self.url = url }

    func load() -> [QuotaSample] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([QuotaSample].self, from: $0) } ?? []
    }

    /// Merges with the file first: it may hold readings that could not be loaded at launch. `done` receives
    /// what is now on disk, or nil if the write failed.
    func save(_ new: [QuotaSample], now: Date = Date(), done: (@Sendable ([QuotaSample]?) -> Void)? = nil) {
        queue.async { [self] in
            let saved = try? write(new, now: now)
            done?(saved)
        }
    }

    private func write(_ new: [QuotaSample], now: Date) throws -> [QuotaSample] {
        var all: [String: QuotaSample] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            if let old = try? JSONDecoder().decode([QuotaSample].self, from: data) {
                let cutoff = now.timeIntervalSince1970 - QuotaSample.kept
                for x in old where x.t >= cutoff { all[x.key] = x }
            } else {
                try FileManager.default.setAside(url, prefix: Self.unreadablePrefix)
            }
        }
        for x in new { all[x.key] = x }
        let merged = Array(all.values)
        try JSONEncoder().encode(merged).write(to: url, options: .atomic)
        return merged
    }

    /// Returns once every write asked so far is done.
    func wait() { queue.sync {} }

    /// Every file `reset` would erase.
    var files: [URL] { [url] + FileManager.default.setAside(nextTo: url, prefix: Self.unreadablePrefix) }

    /// Erases the files with `remove`, after the writes already asked. `cleared` is false while the history
    /// itself is still on disk, `ok` while any file is.
    func reset(remove: (URL) throws -> Void) -> (ok: Bool, cleared: Bool) {
        queue.sync {
            var ok = true, cleared = true
            for file in files where FileManager.default.fileExists(atPath: file.path) {
                do { try remove(file) } catch { ok = false; if file == url { cleared = false } }
            }
            return (ok, cleared)
        }
    }
}
