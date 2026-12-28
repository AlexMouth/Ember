import AppKit
import Foundation

/// What a conversation is called and where it can be reopened, next to its usage.
struct SessionNote: Equatable, Sendable {
    var title: String? = nil
    /// Folder it was started in, the only one Claude Code can reopen it from. Nil when it can't be reopened.
    var folder: String? = nil
    /// Automatic summaries and tool calls, in order (see `SessionMarks`).
    var summaries: [Entry] = []
    var tools: [Entry] = []
}

/// Titles travel with the usage as entries without tokens: they are cached, read from the added lines only,
/// and kept once the log is deleted, like the rest. `take` sets them apart before anything is counted.
enum SessionTitle {
    static let maxLength = 120
    private static let given = "title|given|", automatic = "title|auto|"

    /// `auto`: the AI chose it, so a name given to the conversation wins.
    static func entry(_ title: String, session: String, auto: Bool) -> Entry {
        Entry(key: (auto ? automatic : given) + session, ts: 0, model: clean(title), project: "",
              input: 0, output: 0, cacheRead: 0, cacheWrite: 0)
    }

    /// On one line, and never longer than a title: some AIs store the whole first message.
    static func clean(_ title: String) -> String {
        let line = title.prefix(1000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > maxLength ? line.prefix(maxLength - 1).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    /// Removes the titles from `entries` and returns them by conversation. An empty title counts as none.
    static func take(from entries: inout [Entry]) -> [String: SessionNote] {
        var names: [String: String] = [:], autos: [String: String] = [:]
        entries.removeAll { e in
            guard e.key.utf8.first == 116 else { return false }  // "t": spares most entries two searches
            if e.key.hasPrefix(given) {
                if !e.model.isEmpty { names[String(e.key.dropFirst(given.count))] = e.model }
            } else if e.key.hasPrefix(automatic) {
                if !e.model.isEmpty { autos[String(e.key.dropFirst(automatic.count))] = e.model }
            } else {
                return false
            }
            return true
        }
        return autos.merging(names) { $1 }.mapValues { SessionNote(title: $0) }
    }
}

/// Reopening a past conversation in Claude Code.
enum SessionResume {
    /// The name Claude Code gives to the folder that holds the logs of a project: anything but letters and
    /// digits becomes a dash. Beyond 200 characters it is cut, and a code is added.
    static func logFolder(_ dir: String) -> String {
        String(decoding: dir.utf16.map { u -> UInt8 in
            let b = u < 128 ? UInt8(u) : 0
            return (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) ? b : 45
        }, as: UTF8.self)
    }

    /// The folder a conversation was started in, among those it worked in. Claude Code only finds it from there.
    static func folder(log path: String, dirs: Set<String>) -> String? {
        let name = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return dirs.sorted().first {
            let own = logFolder($0)
            return own == name || (own.count > 200 && name.hasPrefix(own.prefix(200)))
        }
    }

    /// What to paste in a terminal, nil when the conversation can't be reopened.
    static func command(_ s: SessionInfo) -> String? {
        guard s.provider == "claude", let folder = s.folder, UUID(uuidString: s.id) != nil else { return nil }
        return "cd \(ClaudeLink.quoted(folder)) && claude --resume \(s.id)"
    }

    static func copy(_ command: String, to board: NSPasteboard = .general) {
        board.clearContents()
        board.setString(command, forType: .string)
    }
}

extension SessionInfo {
    /// Hidden in discreet mode: a title can tell what the work is about.
    var shownTitle: String? { Discreet.hides ? nil : title }

    /// The project, when a title is shown and says something else (an emoji in front makes no difference).
    var projectBesideTitle: String? {
        guard let shownTitle else { return nil }
        func words(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }
        return words(shownTitle) == words(projectTitle) ? nil : projectTitle
    }
}
