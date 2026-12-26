import Foundation

struct Detected: UsageProvider {
    let id: String
    let name: String
    let symbol: String
    let probes: [String]
    let reason: String
    /// Where it was found; before that, its first places only (the command-line ones are many).
    var paths: [String] {
        let found = probes.filter(exists)
        return found.isEmpty ? Array(probes.prefix(2)) : found
    }
    func installed() -> Bool { probes.contains(where: exists) }
    func scan(cache: FileCache) -> ScanOutput { ScanOutput() }
}
