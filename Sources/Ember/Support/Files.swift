import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser.path

func expand(_ p: String) -> String {
    p.hasPrefix("~") ? home + p.dropFirst() : p
}

func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: expand(p)) }

func shortProject(_ cwd: String) -> String {
    if cwd.isEmpty { return "—" }
    if cwd == home { return "~" }
    return (cwd as NSString).lastPathComponent
}

enum Paths {
    /// ~/Library/Application Support/Ember, created once.
    static let support: String = {
        let p = home + "/Library/Application Support/Ember"
        try? FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }()
}

extension FileManager {
    /// Renames a file that cannot be decoded, so it is neither lost nor overwritten.
    func setAside(_ url: URL, prefix: String) throws {
        let name = prefix + "\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).json"
        try moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
    }

    /// The files set aside next to `url`.
    func setAside(nextTo url: URL, prefix: String) -> [URL] {
        let dir = url.deletingLastPathComponent()
        return ((try? contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted()
            .map { dir.appendingPathComponent($0) }
    }
}

func expandHome(_ s: String) -> String { (s as NSString).expandingTildeInPath }
