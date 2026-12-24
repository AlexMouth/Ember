import Foundation

/// Tells apart projects that share a name. A project is its folder, whichever AI worked there, and its name shows
/// just enough of the parent folders to be unique. Usage read without a folder only has the name it was given.
struct ProjectNames: Sendable {
    /// Name of each project, by key.
    private(set) var labels: [String: String] = [:]
    /// Folders that share a name.
    private var folders: [String: [String]] = [:]

    /// `keys` are the `UsageRecord.projectKey` of all the usage.
    init(_ keys: some Sequence<String>) {
        let all = Set(keys)
        folders = Dictionary(grouping: all.filter(Self.isFolder).sorted(), by: shortProject)
        for (name, paths) in folders {
            let parts = paths.map { path -> [Substring] in
                let shown = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
                return shown.split(separator: "/")
            }
            for (i, path) in paths.enumerated() {
                let depth = paths.count == 1 ? 1 : (1...).first { n in
                    n >= parts.map(\.count).max()!
                        || !parts.indices.contains { $0 != i && parts[$0].suffix(n) == parts[i].suffix(n) }
                }!
                labels[path] = depth == 1 ? name : parts[i].suffix(depth).joined(separator: "/")
            }
        }
        for key in all where !Self.isFolder(key) {
            labels[key] = folders[key] == nil ? key : "\(key) (dossier inconnu)"
        }
    }

    /// Key shared by every temporary folder the Claude app makes for a chat without a project.
    static let temporary = "ember:no-project"

    /// "scratch-2026-10-19-a88a25". A project created inside one keeps its own name.
    static func isTemporary(_ key: String) -> Bool {
        shortProject(key).range(of: #"^scratch-20\d{2}-\d{2}-\d{2}-[0-9a-f]+$"#, options: .regularExpression) != nil
    }

    /// Full paths start with a slash, which a name never does.
    static func isFolder(_ key: String) -> Bool { key.hasPrefix("/") }

    /// Key of a project, without the trailing slash some logs have.
    static func key(dir: String?, name: String) -> String {
        guard var d = dir, isFolder(d) else { return name }
        while d.count > 1, d.hasSuffix("/") { d.removeLast() }
        return d
    }

    /// Usage without a folder joins the only folder of that name. Cursor and Gemini CLI use their own
    /// name when they know of no project, so it never joins anything.
    func resolve(_ key: String, provider: String) -> String {
        if Self.isTemporary(key) { return Self.temporary }
        guard !Self.isFolder(key), key != provider, let same = folders[key], same.count == 1 else { return key }
        return same[0]
    }

    func label(_ key: String) -> String {
        if key == Self.temporary { return tr("Sessions sans projet", "Chats without a project") }
        return labels[key] ?? (Self.isFolder(key) ? shortProject(key) : key)
    }
}
