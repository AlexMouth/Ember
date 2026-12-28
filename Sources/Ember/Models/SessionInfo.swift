import Foundation

/// A Claude Code conversation.
struct SessionInfo: Codable, Equatable, Identifiable {
    var id: String
    var projectKey: String
    var project: String
    var model: String
    var start: Date
    var last: Date
    var messages: Int
    var tokens: Int
    var cost: Double
    /// Time spent in the conversation, pauses left out.
    var active: TimeInterval
    /// Agent that ran it.
    var provider: String = "claude"
    /// Tokens sent with the last message: the whole conversation the AI rereads. Nil in older saved scans.
    var context: Int? = nil
    /// Cost of the last message, and the average of the first five, to show how much a message costs more now.
    var lastCost: Double? = nil
    var earlyCost: Double? = nil
    /// True when its prompt cache is kept for one hour instead of five minutes. Nil in older saved scans.
    var cacheHour: Bool? = nil
    /// Cost of each message from first to last, averaged by groups in a long conversation (see `SessionCurve`).
    var curve: [Double]? = nil
    /// Its title, when the AI keeps one. Show `shownTitle` instead, which discreet mode hides.
    var title: String? = nil
    /// Folder it can be reopened from (see `SessionResume`).
    var folder: String? = nil
    /// Sub-agents it started, their messages and what they cost, all counted in the totals above. Nil when none.
    var agents: Int? = nil
    var agentMessages: Int? = nil
    var agentCost: Double? = nil
    /// Automatic summaries, with their effect on the price of the messages. Nil when none.
    var summaries: [AutoSummary]? = nil
    /// Estimated cost by kind of tool (see `ToolCost`). Nil when unknown.
    var tools: [String: Double]? = nil
    /// When it was active in each project, as "start, end, start, end…" (see `ProjectTime`). Nil in older saved scans.
    var spells: [String: [Double]]? = nil

    /// Messages of the conversation itself: the curve only follows these.
    var mainMessages: Int { messages - (agentMessages ?? 0) }

    /// Live while the last message is under ten minutes old.
    var isLive: Bool { Date().timeIntervalSince(last) < Self.pause }

    /// Agents whose logs tell each conversation apart, message by message. Kiro and Cursor only keep
    /// one estimated total per conversation, with neither length nor tokens worth listing.
    static let providers: Set<String> = ["claude", "codex", "gemini", "mistral"]

    /// Without a message for this long, the conversation is on a break.
    static let pause: TimeInterval = 600

    /// Sum of the gaps between messages, breaks left out.
    static func activeTime(_ ts: [Double]) -> TimeInterval {
        let t = ts.sorted()
        return zip(t, t.dropFirst()).reduce(0) { $1.1 - $1.0 < pause ? $0 + $1.1 - $1.0 : $0 }
    }

    /// The conversations of one agent, most recent first. `known` may give back one already worked out: it receives
    /// the conversation and the places of its entries, before anything is computed.
    static func all(from entries: [Entry], provider: String = "claude", names: ProjectNames = ProjectNames([]),
                    notes: [String: SessionNote] = [:], known: (String, [Int]) -> SessionInfo? = { _, _ in nil }) -> [SessionInfo] {
        // The same few folders come back in thousands of messages.
        var keys: [String: String] = [:]
        func projectKey(_ e: Entry) -> String {
            let raw = ProjectNames.key(dir: e.dir, name: e.project)
            if let known = keys[raw] { return known }
            let key = names.resolve(raw, provider: provider)
            keys[raw] = key
            return key
        }
        // Places rather than copies: most conversations did not move since the last time.
        var places: [String: [Int]] = [:]
        for (i, e) in entries.enumerated() { if let s = e.session { places[s, default: []].append(i) } }
        return places.compactMap { id, own -> SessionInfo? in
            if let same = known(id, own) { return same }
            let mine = own.map { entries[$0] }
            guard let newest = mine.max(by: { $0.ts < $1.ts }) else { return nil }
            let key = projectKey(newest)
            let byTime = mine.sorted(by: Entry.inTime)
            let price = { (e: Entry) in Pricing.shared.cost(UsageRecord(e, provider: provider)) }
            // A sub-agent works beside the conversation, with a memory of its own: it counts in the total only.
            let own = byTime.filter { $0.agent == nil }, main = own.isEmpty ? byTime : own
            let helpers = own.isEmpty ? [] : byTime.filter { $0.agent != nil }
            let costs = main.map(price), helpersCost = helpers.reduce(0) { $0 + price($1) }
            let early = costs.prefix(5), latest = main.last ?? newest
            let note = notes[id]
            let tools = ToolCost.byTool(messages: byTime, tools: note?.tools ?? [], summaries: note?.summaries ?? [], cost: price)
            let summaries = AutoSummary.all((note?.summaries ?? []).filter { $0.agent == nil }, times: main.map(\.ts), costs: costs)
            return SessionInfo(
                id: id, projectKey: key, project: names.label(key), model: latest.model,
                start: Date(timeIntervalSince1970: mine.map(\.ts).min() ?? newest.ts),
                last: Date(timeIntervalSince1970: newest.ts), messages: mine.count,
                tokens: mine.reduce(0) { $0 + $1.input + $1.output + $1.cacheRead + $1.cacheWrite },
                cost: costs.reduce(0, +) + helpersCost,
                active: activeTime(mine.map(\.ts)), provider: provider,
                context: latest.prompt ?? (latest.input + latest.cacheRead + latest.cacheWrite),
                lastCost: costs.last, earlyCost: early.isEmpty ? nil : early.reduce(0, +) / Double(early.count),
                cacheHour: mine.contains { ($0.cacheWrite1h ?? 0) > 0 }, curve: SessionCurve.points(costs),
                title: note?.title, folder: note?.folder,
                agents: helpers.isEmpty ? nil : Set(helpers.map(\.agent)).count, agentMessages: helpers.isEmpty ? nil : helpers.count,
                agentCost: helpers.isEmpty ? nil : helpersCost,
                summaries: summaries.isEmpty ? nil : summaries, tools: tools.isEmpty ? nil : tools,
                spells: ProjectTime.spells(mine.map { ($0.ts, projectKey($0)) }))
        }
        .sorted { ($0.last, $0.id) > ($1.last, $1.id) }
    }
}

extension SessionInfo {
    /// Sessions that touch the period, in the project picked. A session can use several models, so the model is ignored.
    static func matching(_ sessions: [SessionInfo], _ f: UsageFilter) -> [SessionInfo] {
        let from = f.from.flatMap(Day.date) ?? .distantPast
        let end = f.to.flatMap(Day.date).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? .distantFuture
        return sessions.filter { $0.last >= from && $0.start < end && (f.project == nil || $0.projectKey == f.project) }
    }
}

extension SessionInfo {
    var projectTitle: String { project.isEmpty ? tr("Sans projet", "No project") : project }

    /// Sessions whose title, project or model contains every word, whatever the case and the accents.
    static func search(_ sessions: [SessionInfo], _ query: String) -> [SessionInfo] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return sessions }
        return sessions.filter { s in
            words.allSatisfy { s.shownTitle?.localizedStandardContains($0) == true || s.projectTitle.localizedStandardContains($0) || s.model.localizedStandardContains($0)
                || modelName(s.model).localizedStandardContains($0) }
        }
    }
}
