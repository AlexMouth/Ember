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
    var id: String { "\(provider)|\(model)|\(project)|\(day)" }
    var totalTokens: Int { input + output + cacheRead + cacheWrite }

    mutating func add(_ o: UsageRecord) {
        input += o.input; output += o.output
        cacheRead += o.cacheRead; cacheWrite += o.cacheWrite
        cacheWrite1h += o.cacheWrite1h
        messages += o.messages
        estimated = estimated || o.estimated
    }
}

extension UsageRecord {
    /// One entry on its own. Every cost starts from here, so no token count is left out.
    init(_ e: Entry, provider: String, day: String = "") {
        self.init(provider: provider, model: e.model, project: e.project, day: day, input: e.input, output: e.output,
                  cacheRead: e.cacheRead, cacheWrite: e.cacheWrite, cacheWrite1h: e.cacheWrite1h ?? 0,
                  messages: 1, estimated: e.estimated)
    }
}

/// An hourly event, kept so rolling windows (5 h) can be computed offline.
struct HourBucket: Codable, Hashable {
    var provider: String
    var hour: Int  // unix seconds / 3600
    var tokens: Int
    var cost: Double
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
    static func parse(_ s: String) -> Date? { iso.date(from: s) ?? isoPlain.date(from: s) }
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

/// The Claude Code conversation that produced the most recent activity.
struct SessionInfo: Equatable {
    var project: String
    var model: String
    var start: Date
    var last: Date
    var messages: Int
    var tokens: Int
    var cost: Double
    /// Time spent in the conversation, pauses left out.
    var active: TimeInterval

    /// Live while the last message is under ten minutes old.
    var isLive: Bool { Date().timeIntervalSince(last) < Self.pause }

    /// Without a message for this long, the conversation is on a break.
    static let pause: TimeInterval = 600

    /// Sum of the gaps between messages, breaks left out.
    static func activeTime(_ ts: [Double]) -> TimeInterval {
        let t = ts.sorted()
        return zip(t, t.dropFirst()).reduce(0) { $1.1 - $1.0 < pause ? $0 + $1.1 - $1.0 : $0 }
    }

    static func latest(from entries: [Entry]) -> SessionInfo? {
        guard let newest = entries.filter({ $0.session != nil }).max(by: { $0.ts < $1.ts }), let id = newest.session
        else { return nil }
        let mine = entries.filter { $0.session == id }
        let cost = mine.reduce(0.0) { $0 + Pricing.shared.cost(UsageRecord($1, provider: "claude")) }
        return SessionInfo(
            project: newest.project, model: newest.model,
            start: Date(timeIntervalSince1970: mine.map(\.ts).min() ?? newest.ts),
            last: Date(timeIntervalSince1970: newest.ts), messages: mine.count,
            tokens: mine.reduce(0) { $0 + $1.input + $1.output + $1.cacheRead + $1.cacheWrite }, cost: cost,
            active: activeTime(mine.map(\.ts)))
    }
}
