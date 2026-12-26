import AppKit

/// The pages of the window, in the order of its sidebar. ⌘1 to ⌘9 open the first nine.
struct Sidebar {
    var withQuota: [ProviderInfo] = [], agents: [ProviderInfo] = [], detected: [ProviderInfo] = []

    var pages: [String] { ["overview", "analyses", "compare"] + (withQuota + agents + detected).map(\.id) + ["sources"] }

    /// "⌘4" for the fourth page, nil after the ninth.
    func shortcut(_ page: String) -> String? {
        pages.prefix(9).firstIndex(of: page).map { "⌘\($0 + 1)" }
    }

    /// Keys of the digits 1 to 9, by position: on a French keyboard they write "&é\"…" without Shift.
    private static let row: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25], pad: [UInt16] = [83, 84, 85, 86, 87, 88, 89, 91, 92]

    /// Page asked by a key, nil when it is not one of the shortcuts.
    func page(key: UInt16, modifiers: NSEvent.ModifierFlags) -> String? {
        guard modifiers.intersection([.command, .shift, .option, .control]) == .command,
              let i = Self.row.firstIndex(of: key) ?? Self.pad.firstIndex(of: key), i < pages.count else { return nil }
        return pages[i]
    }
}

extension Store {
    var sidebar: Sidebar {
        var s = Sidebar()
        for p in providers {
            if !quotas(for: p.id).isEmpty { s.withQuota.append(p); continue }
            switch p.status {
            case .active: s.agents.append(p)
            case .detectedNoData: s.detected.append(p)
            default: break
            }
        }
        return s
    }
}

/// Conversations kept at the top of the history.
enum SessionPins {
    /// The oldest pins go first beyond this.
    static let max = 50

    static func list(_ saved: String) -> [String] { saved.split(separator: "\n").map(String.init) }

    static func toggle(_ id: String, in saved: String) -> String {
        let ids = list(saved)
        return (ids.contains(id) ? ids.filter { $0 != id } : (ids + [id]).suffix(max)).joined(separator: "\n")
    }

    /// Pinned ones first; each group keeps its order.
    static func first(_ sessions: [SessionInfo], pins: Set<String>) -> [SessionInfo] {
        pins.isEmpty ? sessions : sessions.filter { pins.contains($0.id) } + sessions.filter { !pins.contains($0.id) }
    }
}

extension Store {
    var pins: Set<String> { Set(SessionPins.list(pinnedSessions)) }
    func togglePin(_ id: String) { pinnedSessions = SessionPins.toggle(id, in: pinnedSessions) }
}
