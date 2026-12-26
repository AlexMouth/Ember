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
