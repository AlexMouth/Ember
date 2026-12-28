import Foundation

/// A single usage event, before aggregation.
struct Entry: Codable, Hashable, Sendable {
    var key: String  // dedupe key
    var ts: Double  // unix seconds
    var model: String
    var project: String
    var input: Int
    var output: Int
    var cacheRead: Int
    var cacheWrite: Int
    var estimated: Bool = false
    var session: String? = nil  // conversation id, when the source exposes one
    var cacheWrite1h: Int? = nil  // part of `cacheWrite` kept for one hour, nil when the source does not say
    var dir: String? = nil  // full path of the project, when the source exposes one
    /// Tokens sent in this request, cache included. Nil unless the entry is known to be a single request.
    var prompt: Int? = nil
    /// True when Claude's fast mode was used. Nil otherwise, or when the source does not say.
    var fast: Bool? = nil
    /// Web searches billed apart from the tokens (Claude). Nil when none.
    var searches: Int? = nil
    /// Where the request ran, when it costs more than elsewhere ("us" for Claude). Nil otherwise.
    var region: String? = nil
    /// The requests behind one entry, when the source lists them: each one can be long on its own.
    var steps: [Step]? = nil
    /// The sub-agent that sent it, nil for the conversation itself.
    var agent: String? = nil

    struct Step: Codable, Hashable, Sendable {
        var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, cacheWrite1h = 0
        var prompt: Int { input + cacheRead + cacheWrite }
    }

    /// Oldest first, always the same way.
    static func inTime(_ a: Entry, _ b: Entry) -> Bool { a.ts != b.ts ? a.ts < b.ts : a.key < b.key }

    /// Which of two copies of the same usage to keep: exact over estimated, then the most complete, then `self`.
    func supersedes(_ other: Entry) -> Bool {
        if estimated != other.estimated { return other.estimated }
        if output != other.output { return output > other.output }
        return detail >= other.detail
    }

    /// The details that change the cost, the first one mattering most.
    private var detail: Int { (cacheWrite1h != nil ? 4 : 0) + (fast == true ? 2 : 0) + (prompt != nil ? 1 : 0) }
}

/// A quota window read from a local file or a live endpoint.
struct QuotaWindow: Codable, Hashable, Identifiable, Sendable {
    var provider: String
    var label: String  // "5 h", "7 j"
    var usedPercent: Double
    var resetsAt: Date?
    var source: String  // "local log" | "live"
    var id: String { provider + label }
}

struct ScanOutput: Sendable {
    var entries: [Entry] = []
    var quotas: [QuotaWindow] = []
    var quotaSamples: [QuotaSample] = []
    /// Title and folder of the conversations, by id.
    var notes: [String: SessionNote] = [:]
    /// What could not be read, shown to the user. The usage read before still counts.
    var warning: String? = nil
}

protocol UsageProvider: Sendable {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
    var paths: [String] { get }
    /// True when the usage of deleted logs is kept: it still counts once the AI is uninstalled.
    var keepsHistory: Bool { get }
    func installed() -> Bool
    func scan(cache: FileCache) -> ScanOutput
}

extension UsageProvider {
    var keepsHistory: Bool { false }
    /// Scans an AI that is installed, or whose past usage is kept.
    func scanIfNeeded(cache: FileCache) -> ScanOutput? { installed() || keepsHistory ? scan(cache: cache) : nil }
}
