import Foundation

/// One aggregated bucket: a provider + model + project on a given local day.
struct UsageRecord: Codable, Hashable, Identifiable {
    var provider: String
    var model: String
    var project: String
    var day: String  // yyyy-MM-dd, local time
    var input: Int = 0
    var output: Int = 0
    var cacheRead: Int = 0
    var cacheWrite: Int = 0
    /// Part of `cacheWrite` kept for one hour, billed at a higher price. Not added to `totalTokens` again.
    var cacheWrite1h: Int = 0
    var messages: Int = 0
    /// True when the token split is unknown and the cost uses a blended rate.
    var estimated: Bool = false
    /// What its long or fast requests add to the cost, nil when there are none.
    var extra: ExtraTokens? = nil
    /// Folder of the project, or its name when the folder is unknown (see `ProjectNames`). Never shown nor exported.
    var projectKey: String = ""
    var id: String { "\(provider)|\(model)|\(projectKey.isEmpty ? project : projectKey)|\(day)" }
    /// Claude Code writes `<synthetic>` for its own messages, which cost nothing.
    var needsPrice: Bool { !model.isEmpty && model != "<synthetic>" && totalTokens > 0 }
    var totalTokens: Int { input + output + cacheRead + cacheWrite }

    mutating func add(_ o: UsageRecord) {
        input += o.input; output += o.output
        cacheRead += o.cacheRead; cacheWrite += o.cacheWrite
        cacheWrite1h += o.cacheWrite1h
        messages += o.messages
        estimated = estimated || o.estimated
        if let more = o.extra {
            var sum = extra ?? ExtraTokens()
            sum.add(more)
            extra = sum
        }
    }
}

extension UsageRecord {
    /// One entry on its own. Every cost starts from here, so neither a token count nor the day's price is left out.
    init(_ e: Entry, provider: String) {
        let day = Day.string(Date(timeIntervalSince1970: e.ts))
        self.init(provider: provider, model: e.model, project: e.project, day: day, input: e.input, output: e.output,
                  cacheRead: e.cacheRead, cacheWrite: e.cacheWrite, cacheWrite1h: e.cacheWrite1h ?? 0,
                  messages: 1, estimated: e.estimated,
                  extra: SpecialPrice.extra(e, provider: provider, day: day),
                  projectKey: ProjectNames.key(dir: e.dir, name: e.project))
    }
}

/// An hourly event, kept so rolling windows (5 h) can be computed offline.
struct HourBucket: Codable, Hashable {
    var provider: String
    var hour: Int  // unix seconds / 3600
    var tokens: Int
    var cost: Double
    var projectKey = ""
    var model = ""
}

enum ProviderStatus: Equatable {
    case active(records: Int)
    case detectedNoData(reason: String)
    case notInstalled
}

struct ProviderInfo: Identifiable, Equatable {
    var id: String
    var name: String
    var symbol: String
    var status: ProviderStatus
    var paths: [String]  // what the app reads, shown in the privacy pane
    var installed = true  // false: only the usage of its deleted logs is left
    var warning: String? = nil  // what the last scan could not read
}

enum Day {
    static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent  // follows a time-zone change without relaunching
        return f
    }()
    static func string(_ d: Date) -> String { fmt.string(from: d) }
    static func date(_ s: String) -> Date? { fmt.date(from: s) }
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let isoPlain = ISO8601DateFormatter()
    static func parse(_ s: String) -> Date? { utc(s) ?? iso.date(from: s) ?? isoPlain.date(from: s) }

    /// "2026-05-01T10:00:00Z", with or without milliseconds: what the logs use. The formatters took
    /// most of a first scan. Anything else, or any invalid date, returns nil and is left to them.
    static func utc(_ s: String) -> Date? {
        let u = Array(s.utf8)
        guard u.count == 20 || u.count == 24, u.last == UInt8(ascii: "Z") else { return nil }
        for (i, c) in zip([4, 7, 10, 13, 16], "--T::".utf8) where u[i] != c { return nil }
        if u.count == 24, u[19] != UInt8(ascii: ".") { return nil }
        func number(_ from: Int, _ count: Int) -> Int? {
            var n = 0
            for c in u[from..<from + count] {
                guard c >= 48, c <= 57 else { return nil }
                n = n * 10 + Int(c) - 48
            }
            return n
        }
        guard let y = number(0, 4), let m = number(5, 2), let d = number(8, 2),
              let h = number(11, 2), let min = number(14, 2), let sec = number(17, 2),
              let ms = u.count == 24 ? number(20, 3) : 0,
              y >= 1970, (1...12).contains(m), d >= 1, h < 24, min < 60, sec < 60 else { return nil }
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard d <= lengths[m - 1] else { return nil }
        let before = y - 1
        // Split in typed steps: one long expression is too slow to type-check for some compilers.
        let yearDays: Int = before * 365 + before / 4 - before / 100 + before / 400 - 719_162  // up to 1970-01-01
        let monthDays: Int = lengths[..<(m - 1)].reduce(0, +)
        let days: Int = yearDays + monthDays + d - 1
        let seconds: Int = days * 86400 + h * 3600 + min * 60 + sec
        let millis: Int = seconds * 1000 + ms
        return Date(timeIntervalSince1970: Double(millis) / 1000)
    }
}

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

    /// The conversations of one agent, most recent first.
    static func all(from entries: [Entry], provider: String = "claude", names: ProjectNames = ProjectNames([]),
                    notes: [String: SessionNote] = [:]) -> [SessionInfo] {
        Dictionary(grouping: entries.filter { $0.session != nil }, by: { $0.session! }).compactMap { id, mine in
            guard let newest = mine.max(by: { $0.ts < $1.ts }) else { return nil }
            let key = names.resolve(ProjectNames.key(dir: newest.dir, name: newest.project), provider: provider)
            let byTime = mine.sorted { ($0.ts, $0.key) < ($1.ts, $1.key) }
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
                summaries: summaries.isEmpty ? nil : summaries, tools: tools.isEmpty ? nil : tools)
        }
        .sorted { ($0.last, $0.id) > ($1.last, $1.id) }
    }
}
