import Foundation

/// Tokens to bill once more, on top of the usual price. Kept as tokens rather than dollars, so a new price
/// applies to them as well. They are never shown: the real counts do not change.
struct ExtraTokens: Codable, Hashable, Sendable {
    var input = 0.0
    var output = 0.0
    var cacheRead = 0.0
    var cacheWrite = 0.0  // five minutes only, unlike `UsageRecord.cacheWrite`
    var cacheWrite1h = 0.0
    /// Web searches, billed per search rather than per token. Nil in what earlier versions saved.
    var searches: Int? = nil

    mutating func add(_ o: ExtraTokens) {
        input += o.input; output += o.output
        cacheRead += o.cacheRead
        cacheWrite += o.cacheWrite; cacheWrite1h += o.cacheWrite1h
        if let s = o.searches { searches = (searches ?? 0) + s }
    }

    /// Adds `tokens` billed `input` and `output` times more.
    fileprivate mutating func add(_ t: Entry.Step, input i: Double, output o: Double) {
        let fiveMinutes = Double(max(0, t.cacheWrite - t.cacheWrite1h))
        input += Double(t.input) * i; output += Double(t.output) * o
        cacheRead += Double(t.cacheRead) * i
        cacheWrite += fiveMinutes * i; cacheWrite1h += Double(t.cacheWrite1h) * i
    }
}

/// Requests billed above the usual price. The vendors' pages give these rules, checked by hand:
/// models.dev does not say whether a threshold applies to a request or to a whole session.
/// They live in `price-rules.json` (see `PriceRules`), so a signed update can change them.
enum SpecialPrice {
    typealias Long = PriceRules.Long

    static let store = RuleStore(PriceRules.bundled())

    /// Keys of the price table: a model priced from another entry has no rule.
    static var long: [String: Long] { store.current.long }

    /// Google answers with another model, at its price, from that day on.
    static var billedAs: [String: PriceRules.Target] { store.current.billedAs }

    /// The model's own prices before `day`, then those of the model it is billed as.
    static func join(_ own: [DatedPrice], _ other: [DatedPrice], from day: String) -> [DatedPrice] {
        guard let oldest = own.first?.price, let next = PriceBook.price(other, on: day) else { return own }
        let before = own.filter { $0.from < day }
        return (before.isEmpty ? [DatedPrice(from: "", price: oldest)] : before)
            + [DatedPrice(from: day, price: next)] + other.filter { $0.from > day }
    }

    /// Claude's fast mode multiplies every price, whatever the size of the request.
    static var fast: [String: Double] { store.current.fast }

    static let vendors = ["claude": "anthropic/", "codex": "openai/", "gemini": "google/"]

    /// Must be called on one request, before any addition: several short requests are not a long one.
    /// When the entry lists its requests (`steps`), each one is judged on its own size.
    static func extra(_ e: Entry, provider: String, day: String) -> ExtraTokens? {
        let isFast = e.fast == true, smallestThreshold = store.smallestThreshold
        let mayBeLong = (e.prompt ?? 0) > smallestThreshold || (e.steps ?? []).contains { $0.prompt > smallestThreshold }
        let searches = e.searches ?? 0
        guard !e.estimated, isFast || mayBeLong || e.region != nil || searches > 0,
              let vendor = vendors[provider] else { return nil }
        // Cheap test first: cleaning up the name uses a regular expression, and there can be many requests.
        let name = vendor + e.model.lowercased()
        func rule<T>(_ rules: [String: T]) -> T? {
            guard rules.keys.contains(where: { name.hasPrefix($0) }) else { return nil }
            return rules[vendor + Pricing.normalize(e.model)] ?? rules[vendor]  // the vendor's own rule covers every model
        }
        let rules = store.current
        // Fast mode and the region raise every request; a long request raises its own tokens once more.
        var base = 1.0
        if isFast, let times = rule(rules.fast) { base *= times }
        if let r = e.region, let times = rules.region[vendor + r] { base *= times }
        var x = ExtraTokens()
        let oneHour = e.cacheWrite1h ?? 0
        let whole = Entry.Step(input: e.input, output: e.output, cacheRead: e.cacheRead, cacheWrite: e.cacheWrite,
                               cacheWrite1h: min(oneHour, e.cacheWrite))
        if base != 1 { x.add(whole, input: base - 1, output: base - 1) }
        if mayBeLong, let r = rule(rules.long), r.until.map({ day < $0 }) ?? true {
            let requests = e.steps ?? (e.prompt.map { _ in [whole] } ?? [])
            let prompts = e.steps.map { $0.map(\.prompt) } ?? [e.prompt ?? 0]
            for (step, prompt) in zip(requests, prompts) where prompt > r.threshold {
                x.add(step, input: base * (r.input - 1), output: base * (r.output - 1))
            }
        }
        if searches > 0, rules.perSearch[vendor] != nil { x.searches = searches }
        return x == ExtraTokens() ? nil : x
    }

    /// The user's own prices apply as they are, and the price of a similar model says nothing about this one.
    static func applies(to price: PriceResult) -> Bool {
        guard price.source == .modelsDev, !price.approximate else { return false }
        let rules = store.current
        let vendor = price.key.firstIndex(of: "/").map { String(price.key[...$0]) } ?? ""
        return rules.long[price.key] != nil || rules.fast[price.key] != nil || rules.fast[vendor] != nil
            || rules.region.keys.contains { $0.hasPrefix(vendor) } || rules.perSearch[vendor] != nil
    }

    /// Dollars for the searches of `x`, at the price of the vendor of `key`.
    static func searchCost(_ x: ExtraTokens, key: String) -> Double {
        guard let n = x.searches, let slash = key.firstIndex(of: "/") else { return 0 }
        return Double(n) * (store.current.perSearch[String(key[...slash])] ?? 0)
    }
}
