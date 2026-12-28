import Foundation
import SwiftUI

/// Automatic summaries and tool calls travel with the usage as entries of their own, like the titles (see `SessionTitle`):
/// read once, cached, and set apart by `take` before anything is counted.
enum SessionMarks {
    static let summary = "summary|", tool = "tool|"
    /// Tokens of one image, about: its size in the log says nothing of it.
    static let imageTokens = 1500

    /// Claude Code replaced the start of the conversation with a summary: `input` tokens before, `output` after.
    static func summaryEntry(_ d: [String: Any], session: String) -> Entry? {
        guard d["subtype"] as? String == "compact_boundary", d["sessionId"] as? String == session,
              let t = (d["timestamp"] as? String).flatMap(Day.parse) else { return nil }
        let m = d["compactMetadata"] as? [String: Any]
        return Entry(key: summary + (d["uuid"] as? String ?? "\(session)|\(t.timeIntervalSince1970)"), ts: t.timeIntervalSince1970, model: "", project: "",
                     input: int(m?["preTokens"]), output: int(m?["postTokens"]), cacheRead: 0, cacheWrite: 0,
                     session: session, agent: agent(d))
    }

    /// The tools a line calls (`output`: size of the request) or answers for (`input`: size of the answer).
    /// Both halves share a key, and `joined` puts them together. Sizes are estimates: the logs don't give them.
    static func toolEntries(_ d: [String: Any]) -> [Entry] {
        guard let sid = d["sessionId"] as? String, let t = (d["timestamp"] as? String).flatMap(Day.parse),
              let blocks = (d["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return [] }
        return blocks.compactMap { b in
            func entry(_ id: String, name: String, input: Int, output: Int) -> Entry {
                Entry(key: tool + id, ts: t.timeIntervalSince1970, model: name, project: "", input: input, output: output,
                      cacheRead: 0, cacheWrite: 0, session: sid, agent: agent(d))
            }
            switch b["type"] as? String {
            case "tool_use":
                guard let id = b["id"] as? String, let name = b["name"] as? String else { return nil }
                return entry(id, name: ToolFamily.key(name), input: 0, output: tokens(b["input"]))
            case "tool_result":
                guard let id = b["tool_use_id"] as? String else { return nil }
                return entry(id, name: "", input: tokens(b["content"]), output: 0)
            default: return nil
            }
        }
    }

    static func agent(_ d: [String: Any]) -> String? {
        d["isSidechain"] as? Bool == true ? (d["agentId"] as? String ?? "agent") : nil
    }

    /// About four characters a token.
    static func tokens(_ v: Any?) -> Int {
        func size(_ v: Any?) -> Int {
            switch v {
            case let s as String: s.utf8.count
            case let list as [Any]: list.reduce(0) { $0 + size($1) }
            case let d as [String: Any]:
                d["type"] as? String == "image" ? imageTokens * 4 : d.reduce(0) { $0 + $1.key.utf8.count + size($1.value) }
            case nil: 0
            default: 4
            }
        }
        return (size(v) + 3) / 4
    }

    /// The two halves of a tool call, or the same one read twice.
    static func joined(_ a: Entry, _ b: Entry) -> Entry {
        var e = a.ts >= b.ts ? a : b
        e.model = a.model.isEmpty ? b.model : a.model
        e.input = max(a.input, b.input)
        e.output = max(a.output, b.output)
        return e
    }

    static func take(from entries: inout [Entry], into notes: inout [String: SessionNote]) {
        var summaries: [String: [Entry]] = [:], tools: [String: [Entry]] = [:]
        entries.removeAll { e in
            guard let c = e.key.utf8.first, c == 116 || c == 115 else { return false }  // "t" or "s": spares most entries two searches
            if e.key.hasPrefix(tool) { if let s = e.session { tools[s, default: []].append(e) } }
            else if e.key.hasPrefix(summary) { if let s = e.session { summaries[s, default: []].append(e) } }
            else { return false }
            return true
        }
        for (s, list) in summaries { notes[s, default: SessionNote()].summaries = list.sorted(by: Entry.inTime) }
        for (s, list) in tools { notes[s, default: SessionNote()].tools = list.sorted(by: Entry.inTime) }
    }
}

/// Tools gathered by what they do; each connector counts as one.
enum ToolFamily {
    static func key(_ tool: String) -> String {
        if tool.hasPrefix("mcp__") {
            return "mcp:" + (tool.dropFirst(5).components(separatedBy: "__").first ?? "")
        }
        switch tool {
        case "Read", "NotebookRead": return "read"
        case "Write", "Edit", "MultiEdit", "NotebookEdit": return "write"
        case "Bash", "BashOutput", "KillShell", "Monitor": return "terminal"
        case "Grep", "Glob", "LS": return "find"
        case "WebSearch", "WebFetch": return "web"
        case "Task", "Agent", "SendMessage": return "agents"
        default: return tool
        }
    }

    static func name(_ key: String) -> String {
        switch key {
        case "read": return tr("Lecture de fichiers", "Reading files")
        case "write": return tr("Écriture de fichiers", "Writing files")
        case "terminal": return tr("Commandes du terminal", "Terminal commands")
        case "find": return tr("Recherche dans les fichiers", "Searching files")
        case "web": return tr("Recherche et pages web", "Web search and pages")
        case "agents": return tr("Échanges avec les sous-agents", "Exchanges with sub-agents")
        default: break
        }
        guard key.hasPrefix("mcp:") else { return key }
        let server = String(key.dropFirst(4))
        // Connectors of a Claude account are only known by a number.
        if UUID(uuidString: server) != nil { return tr("Connecteur \(server.prefix(4))… (sans nom)", "Connector \(server.prefix(4))… (unnamed)") }
        return tr("Connecteur ", "Connector ") + server.replacingOccurrences(of: "_", with: " ")
    }

    static func symbol(_ key: String) -> String {
        switch key {
        case "read": "doc.text"
        case "write": "square.and.pencil"
        case "terminal": "terminal"
        case "find": "magnifyingglass"
        case "web": "globe"
        case "agents": "person.2"
        default: key.hasPrefix("mcp:") ? "powerplug" : "wrench.and.screwdriver"
        }
    }
}

/// What tools weigh in a conversation. An estimate: a tool's answer stays in the conversation, and each following message
/// pays to read it again, in proportion to its share of what is sent, until an automatic summary removes it.
enum ToolCost {
    /// Cost by tool of one conversation; the main thread and each sub-agent have their own memory.
    static func byTool(messages: [Entry], tools: [Entry], summaries: [Entry], cost: (Entry) -> Double) -> [String: Double] {
        guard !tools.isEmpty else { return [:] }
        var out: [String: Double] = [:]
        let msgs = Dictionary(grouping: messages, by: \.agent), cuts = Dictionary(grouping: summaries, by: \.agent)
        for (agent, mine) in Dictionary(grouping: tools, by: \.agent) {
            guard let list = msgs[agent] else { continue }
            let cut = (cuts[agent] ?? []).map(\.ts).sorted()
            var held: [String: Double] = [:], pending = mine.sorted(by: Entry.inTime)[...], nextCut = cut[...]
            for m in list.sorted(by: Entry.inTime) {
                let whole = cost(m)
                var read = m
                read.output = 0
                read.searches = nil
                read.steps = read.steps?.map { var s = $0; s.output = 0; return s }
                let reading = min(cost(read), whole)
                var wrote = m
                wrote.searches = nil
                let perToken = m.output > 0 ? max(0, cost(wrote) - reading) / Double(m.output) : 0
                while let t = pending.first, t.ts < m.ts {
                    while let c = nextCut.first, c <= t.ts { held = [:]; nextCut.removeFirst() }
                    if !t.model.isEmpty {
                        held[t.model, default: 0] += Double(t.input + t.output)
                        out[t.model, default: 0] += Double(t.output) * perToken  // asking for it is part of an answer
                    }
                    pending.removeFirst()
                }
                while let c = nextCut.first, c <= m.ts { held = [:]; nextCut.removeFirst() }
                let sent = Double(m.input + m.cacheRead + m.cacheWrite), total = held.values.reduce(0, +)
                guard sent > 0, total > 0 else { continue }
                // Claude Code also drops old answers without saying so: tools never weigh more than what was sent.
                let price = reading / max(sent, total)
                for (k, v) in held { out[k, default: 0] += v * price }
            }
        }
        // The estimate never goes over the price of the conversation.
        let all = out.values.reduce(0, +), real = messages.reduce(0) { $0 + cost($1) }
        return all > real && all > 0 ? out.mapValues { $0 * real / all } : out
    }

    struct Row: Identifiable, Equatable {
        var id: String
        var cost: Double
        var share: Double  // of the price of these conversations
    }

    static let shown = 8

    /// The heaviest tools of these conversations; the small ones are put together.
    static func rows(_ sessions: [SessionInfo]) -> [Row] {
        let known = sessions.filter { !($0.tools ?? [:]).isEmpty }
        let total = known.reduce(0) { $0 + $1.cost }
        guard total > 0 else { return [] }
        let sums = known.reduce(into: [String: Double]()) { $0.merge($1.tools ?? [:], uniquingKeysWith: +) }
        let sorted = sums.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        var rows = sorted.prefix(shown).map { Row(id: $0.key, cost: $0.value, share: $0.value / total) }
        let rest = sorted.dropFirst(shown).reduce(0) { $0 + $1.value }
        if rest > 0 { rows.append(Row(id: other, cost: rest, share: rest / total)) }
        return rows.filter { $0.share >= 0.001 }
    }

    static let other = "|other"
    static func name(_ r: Row) -> String { r.id == other ? tr("Autres outils", "Other tools") : ToolFamily.name(r.id) }
}

struct ToolCostCard: View {
    let rows: [ToolCost.Row]

    var body: some View {
        let share = rows.reduce(0) { $0 + $1.share }
        Section_(title: tr("Coût par outil", "Cost by tool"), trailing: tr("estimation", "estimate"), fold: "tools") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                Text(tr("Les outils pèsent environ \(pct(share * 100)) du prix de tes conversations Claude Code. Le reste, ce sont tes messages, les réponses et les consignes de Claude Code.",
                        "Tools weigh about \(pct(share * 100)) of the price of your Claude Code conversations. The rest is your messages, the answers and Claude Code's own instructions."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: r.id == ToolCost.other ? "ellipsis" : ToolFamily.symbol(r.id)).foregroundStyle(EmberTokens.Colors.muted).frame(width: 20)
                                .accessibilityHidden(true)
                            Text(ToolCost.name(r)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text("≈ " + money(r.cost)).monospacedDigit()
                            Text(smallPct(r.share * 100, short: true)).font(.caption.monospacedDigit()).foregroundStyle(EmberTokens.Colors.muted).frame(width: 44, alignment: .trailing)
                        }
                        shareBar(r.share, EmberTokens.Colors.accent)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(tr("Estimation d'après la taille des échanges : les journaux ne donnent pas de prix par outil. Le calcul porte sur les conversations entières de la période.",
                        "Estimated from the size of the exchanges: the logs give no price by tool. It covers the whole conversations of the period."))
                    .font(.caption2).foregroundStyle(EmberTokens.Colors.faint).fixedSize(horizontal: false, vertical: true)
            })
        }
    }
}
