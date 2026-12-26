import Foundation
import SwiftUI
import UserNotifications

/// Erasing and exporting the data.
extension Store {
    /// Files erased by `resetHistory()`: the quota history, the scan cache, the usage of deleted logs
    /// and the totals shown at launch.
    /// Only the cache can be rebuilt.
    var resettableFiles: [URL] { disk.files + cache.files + [lastScan.url] }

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
    func resetHistory(remove: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> Bool {
        let quotas = disk.reset(remove: remove)
        let ok = [cache.reset(remove: remove), lastScan.reset(remove: remove), quotas.ok].allSatisfy { $0 }
        if quotas.cleared {  // else what is still on disk stays on screen
            unsaved = false
            quotasUnsaved = false
            erasures += 1
            index = [:]
            rebuildQuotas()
        }
        rescan = refreshing
        stale = true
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
}
