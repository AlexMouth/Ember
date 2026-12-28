import AppKit
import SwiftUI

/// Room the logs of each AI take on the disk. Only measured: Ember never deletes them.
enum LogSize {
    /// What holds the conversations of each AI: folders, or a database file.
    static let places: [String: [String]] = [
        "claude": ["~/.claude/projects", "~/.config/claude/projects"],
        "codex": ["~/.codex/sessions"],
        "gemini": ["~/.gemini/tmp"],
        "mistral": [MistralVibe.root],
        "kiro": ["~/Library/Application Support/kiro-cli/data.sqlite3"],
        "cursor": [CursorIDE.db],
    ]

    /// Bytes taken by a folder and all it contains, or by a file. A database counts with its side files. Nil when missing.
    static func bytes(at path: String) -> Int64? {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return nil }
        guard isFolder.boolValue else {
            return ["", "-wal", "-shm"].reduce(0) { $0 + fileBytes(URL(fileURLWithPath: url.path + $1)) }
        }
        var total: Int64 = 0
        let all = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while let file = all?.nextObject() as? URL { total += fileBytes(file) }
        return total
    }

    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]

    private static func fileBytes(_ url: URL) -> Int64 {
        guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { return 0 }
        return Int64(v.totalFileAllocatedSize ?? 0)
    }

    /// The size of each AI whose logs are on this Mac, and the heaviest place to open.
    static func measure(_ places: [String: [String]] = places) -> [String: Found] {
        places.compactMapValues { paths in
            let sizes = Set(paths.map { URL(fileURLWithPath: expand($0)).resolvingSymlinksInPath().path })
                .sorted().compactMap { p in bytes(at: p).map { (path: p, bytes: $0) } }
            guard let main = sizes.max(by: { $0.bytes < $1.bytes }) else { return nil }
            return Found(bytes: sizes.reduce(0) { $0 + $1.bytes }, path: main.path)
        }
    }

    struct Found: Equatable, Sendable {
        var bytes: Int64
        var path: String
    }

    static func text(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(Lang.locale))
    }

    /// Opens the folder in the Finder, or the one that holds the file, with the file selected.
    @MainActor static func show(_ path: String) {
        let url = URL(fileURLWithPath: path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return }
        if isFolder.boolValue { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

/// The last sizes measured, away from the main thread: a folder can hold thousands of files.
@MainActor final class LogSizes: ObservableObject {
    static let shared = LogSizes()
    @Published private(set) var found: [String: LogSize.Found] = SnapshotMode.on ? LogSize.measure() : [:]
    private var measuring = false

    func refresh() async {
        guard !measuring, !SnapshotMode.on else { return }
        measuring = true
        let now = await Task.detached(priority: .utility) { LogSize.measure() }.value
        measuring = false
        if now != found { found = now }
    }
}

/// "Journaux : 1,2 Go sur le disque", with a button to open their folder.
struct LogSizeLine: View {
    let provider: String
    @ObservedObject private var sizes = LogSizes.shared

    var body: some View {
        if let f = sizes.found[provider] {
            HStack(spacing: 6) {
                Label(tr("Journaux : \(LogSize.text(f.bytes))", "Logs: \(LogSize.text(f.bytes))"), systemImage: "internaldrive")
                    .foregroundStyle(EmberTokens.Colors.muted).monospacedDigit()
                Button(tr("Ouvrir le dossier", "Open folder")) { LogSize.show(f.path) }
                    .buttonStyle(.link)
                    .help(tr("Montre ces fichiers dans le Finder. Ember ne supprime rien.", "Shows these files in the Finder. Ember deletes nothing."))
            }
            .font(.caption)
        }
    }
}

/// What all the logs weigh together, under the list of AIs.
struct LogSizeTotal: View {
    @ObservedObject private var sizes = LogSizes.shared

    var body: some View {
        let total = sizes.found.values.reduce(0) { $0 + $1.bytes }
        if total > 0 {
            SettingsGroup(tr("Place prise par les journaux", "Room taken by the logs"),
                          footer: tr("Ember lit ces fichiers sans jamais les supprimer. Si tu effaces ceux de Claude Code, Codex, Gemini ou Mistral, l'usage déjà lu reste compté, mais leurs conversations ne pourront plus être reprises.",
                                     "Ember reads these files and never deletes them. If you erase those of Claude Code, Codex, Gemini or Mistral, the usage already read still counts, but their conversations can no longer be resumed.")) {
                HStack {
                    Text(tr("Toutes les IA", "All AIs"))
                    Spacer()
                    Text(LogSize.text(total)).font(.body.weight(.semibold)).monospacedDigit()
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
    }
}
