import Foundation

/// Tokens to bill once more, on top of the usual price. Kept as tokens rather than dollars, so a new price
/// applies to them as well. They are never shown: the real counts do not change.
struct ExtraTokens: Codable, Hashable, Sendable {
    var input = 0.0
    var output = 0.0
    var cacheRead = 0.0
    var cacheWrite = 0.0  // five minutes only, unlike `UsageRecord.cacheWrite`
    var cacheWrite1h = 0.0

    mutating func add(_ o: ExtraTokens) {
        input += o.input; output += o.output
        cacheRead += o.cacheRead
        cacheWrite += o.cacheWrite; cacheWrite1h += o.cacheWrite1h
    }
}

/// Requests billed above the usual price. The vendors' pages give these rules, checked by hand on 2026-12-01:
/// models.dev does not say whether a threshold applies to a request or to a whole session.
enum SpecialPrice {
    /// Above `threshold` prompt tokens (cache included), the whole request costs more.
    struct Long {
        var threshold: Int
        var input: Double  // multiplies the input and cache prices
        var output: Double
        var until: String? = nil  // first day the rule no longer applies
    }

    /// Keys of the price table: a model priced from another entry has no rule.
    static let long: [String: Long] = [
        "anthropic/claude-haiku-5-5": Long(threshold: 100_000, input: 5, output: 5),
        "google/gemini-2.5-pro": Long(threshold: 200_000, input: 2, output: 1.5, until: rerouted),  // see `billedAs`
        "google/gemini-3.1-pro-preview": Long(threshold: 200_000, input: 2, output: 1.5),
        "google/gemini-3.1-pro-preview-customtools": Long(threshold: 200_000, input: 2, output: 1.5),
    ]

    private static let rerouted = "2026-12-01"

    /// Google answers with another model, at its price, from that day on. Also checked by hand on 2026-12-01.
    static let billedAs: [String: (key: String, from: String)] = [
        "google/gemini-2.5-pro": ("google/gemini-3.8-flash", rerouted),
        "google/gemini-2.5-flash": ("google/gemini-3.5-flash-lite", rerouted),
    ]

    /// The model's own prices before `day`, then those of the model it is billed as.
    static func join(_ own: [DatedPrice], _ other: [DatedPrice], from day: String) -> [DatedPrice] {
        guard let oldest = own.first?.price, let next = PriceBook.price(other, on: day) else { return own }
        let before = own.filter { $0.from < day }
        return (before.isEmpty ? [DatedPrice(from: "", price: oldest)] : before)
            + [DatedPrice(from: day, price: next)] + other.filter { $0.from > day }
    }

    /// Claude's fast mode multiplies every price, whatever the size of the request.
    static let fast: [String: Double] = [
        "anthropic/claude-fable-5-2": 2, "anthropic/claude-mythos-5-2": 2,
        "anthropic/claude-opus-5-5": 2, "anthropic/claude-opus-5": 2,
    ]

    private static let smallestThreshold = long.values.map(\.threshold).min() ?? .max

    /// Must be called on one request, before any addition: several short requests are not a long one.
    static func extra(_ e: Entry, provider: String, day: String) -> ExtraTokens? {
        let isFast = e.fast == true, prompt = e.prompt ?? 0
        guard !e.estimated, isFast || prompt > smallestThreshold,
              let vendor = ["claude": "anthropic/", "gemini": "google/"][provider] else { return nil }
        // Cheap test first: cleaning up the name uses a regular expression, and there can be many requests.
        let name = vendor + e.model.lowercased()
        func rule<T>(_ rules: [String: T]) -> T? {
            rules.keys.contains { name.hasPrefix($0) } ? rules[vendor + Pricing.normalize(e.model)] : nil
        }
        var input = 1.0, output = 1.0
        if isFast, let times = rule(fast) { input = times; output = times }
        if prompt > smallestThreshold, let r = rule(long), prompt > r.threshold, r.until.map({ day < $0 }) ?? true {
            input *= r.input; output *= r.output
        }
        guard input != 1 || output != 1 else { return nil }
        let oneHour = e.cacheWrite1h ?? 0
        return ExtraTokens(input: Double(e.input) * (input - 1), output: Double(e.output) * (output - 1),
                           cacheRead: Double(e.cacheRead) * (input - 1),
                           cacheWrite: Double(e.cacheWrite - oneHour) * (input - 1),
                           cacheWrite1h: Double(oneHour) * (input - 1))
    }

    /// The user's own prices apply as they are, and the price of a similar model says nothing about this one.
    static func applies(to price: PriceResult) -> Bool {
        price.source == .modelsDev && !price.approximate && (long[price.key] != nil || fast[price.key] != nil)
    }
}
