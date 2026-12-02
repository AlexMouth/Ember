import Foundation

/// The rules `SpecialPrice` applies: long requests, fast mode, and models billed as another one.
/// A copy comes with the app. A newer one is downloaded from the repository, and kept only when signed
/// with the release key, so the rules can follow the vendors without a new version of Ember.
struct PriceRules: Codable, Equatable, Sendable {
    /// Above `threshold` prompt tokens (cache included), the whole request costs more.
    struct Long: Codable, Equatable, Sendable {
        var threshold: Int
        var input: Double  // multiplies the input and cache prices
        var output: Double
        var until: String? = nil  // first day the rule no longer applies
    }

    /// From `from` on, the model is billed at the price of `key`.
    struct Target: Codable, Equatable, Sendable {
        var key: String
        var from: String
    }

    /// Day the rules were checked: an older file never replaces a newer one.
    var updated: String
    var long: [String: Long] = [:]
    var fast: [String: Double] = [:]
    var billedAs: [String: Target] = [:]
    /// Multiplies every price of the vendor's requests run there, as "anthropic/us".
    var region: [String: Double] = [:]
    /// Dollars per web search, by vendor ("anthropic/").
    var perSearch: [String: Double] = [:]

    static let empty = PriceRules(updated: "")

    init(updated: String, long: [String: Long] = [:], fast: [String: Double] = [:], billedAs: [String: Target] = [:],
         region: [String: Double] = [:], perSearch: [String: Double] = [:]) {
        self.updated = updated
        self.long = long; self.fast = fast; self.billedAs = billedAs
        self.region = region; self.perSearch = perSearch
    }

    /// A missing list is empty: a file written before a list existed stays valid.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updated = try c.decode(String.self, forKey: .updated)
        long = try c.decodeIfPresent([String: Long].self, forKey: .long) ?? [:]
        fast = try c.decodeIfPresent([String: Double].self, forKey: .fast) ?? [:]
        billedAs = try c.decodeIfPresent([String: Target].self, forKey: .billedAs) ?? [:]
        region = try c.decodeIfPresent([String: Double].self, forKey: .region) ?? [:]
        perSearch = try c.decodeIfPresent([String: Double].self, forKey: .perSearch) ?? [:]
    }

    /// Nil unless every value makes sense: a broken file is ignored rather than half applied.
    static func decode(_ data: Data) -> PriceRules? {
        guard let r = try? JSONDecoder().decode(PriceRules.self, from: data) else { return nil }
        func isDay(_ s: String) -> Bool { s.count == 10 && Day.date(s) != nil }
        func isKey(_ s: String) -> Bool { s.contains("/") && s == s.lowercased() }
        func isFactor(_ x: Double) -> Bool { x >= 1 && x <= 20 }
        guard isDay(r.updated),
              r.long.allSatisfy({ isKey($0.key) && $0.value.threshold > 0 && isFactor($0.value.input)
                                  && isFactor($0.value.output) && ($0.value.until.map(isDay) ?? true) }),
              r.fast.allSatisfy({ isKey($0.key) && isFactor($0.value) }),
              r.billedAs.allSatisfy({ isKey($0.key) && isKey($0.value.key) && $0.key != $0.value.key && isDay($0.value.from) }),
              r.region.allSatisfy({ isKey($0.key) && isFactor($0.value) }),
              r.perSearch.allSatisfy({ isKey($0.key) && $0.value >= 0 && $0.value <= 1 })
        else { return nil }
        return r
    }

    static func bundled(_ bundle: Bundle = .module) -> PriceRules {
        bundle.url(forResource: "price-rules", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap(decode) ?? .empty
    }
}

/// The rules in use, shared by the scan threads.
final class RuleStore: @unchecked Sendable {
    private let lock = NSLock()
    private var rules: PriceRules
    private var smallest: Int

    init(_ rules: PriceRules) {
        self.rules = rules
        smallest = Self.smallest(rules)
    }

    var current: PriceRules { lock.lock(); defer { lock.unlock() }; return rules }
    /// Smallest threshold of a long request: most requests are below it and need no other test.
    var smallestThreshold: Int { lock.lock(); defer { lock.unlock() }; return smallest }

    /// Uses `new` when it is newer. True when the rules changed.
    @discardableResult
    func offer(_ new: PriceRules) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard new.updated > rules.updated else { return false }  // a correction needs a later day too
        rules = new
        smallest = Self.smallest(new)
        return true
    }

    private static func smallest(_ r: PriceRules) -> Int { r.long.values.map(\.threshold).min() ?? .max }
}

/// Downloads and keeps the signed rules. Nothing about the user or their usage is sent.
enum RulesDownload {
    static let base = "https://raw.githubusercontent.com/AlexMouth/Ember/main/Sources/Ember/Resources/price-rules.json"
    static let maxBytes = 1_000_000

    /// Saved copy and its signature, read again at launch.
    static var savedPath: String { Paths.support + "/price-rules.json" }

    /// The rules in `data`, when `signature` is the release key's and they are valid.
    static func verified(_ data: Data, signature: String, key: String = Updater.publicKey) -> PriceRules? {
        guard data.count <= maxBytes, Updater.isSigned(data, signature: signature, key: key) else { return nil }
        return PriceRules.decode(data)
    }

    /// Reads the saved copy, checked again: the file could have been changed since.
    static func loadSaved(path: String = savedPath, key: String = Updater.publicKey) -> PriceRules? {
        guard let data = FileManager.default.contents(atPath: path),
              let sig = try? String(contentsOfFile: path + ".sig", encoding: .utf8) else { return nil }
        return verified(data, signature: sig, key: key)
    }

    static func save(_ data: Data, signature: String, path: String = savedPath) {
        // The signature first: a rules file without its own is never read.
        try? FileManager.default.removeItem(atPath: path + ".sig")
        guard (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else { return }
        try? Data(signature.utf8).write(to: URL(fileURLWithPath: path + ".sig"), options: .atomic)
    }

    /// Fetches the rules and their signature. Nil on any failure: the rules in use stay.
    static func fetch() async -> (data: Data, signature: String)? {
        guard let url = URL(string: base), let sigURL = URL(string: base + ".sig"),
              let data = await get(url), let sig = await get(sigURL),
              let signature = String(data: sig, encoding: .utf8) else { return nil }
        return (data, signature)
    }

    private static func get(_ url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await PriceDownload.session.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= maxBytes else { return nil }
        return data
    }

    /// Keeps the downloaded rules when they are signed and newer. True when the rules in use changed.
    static func apply(_ data: Data, signature: String, to store: RuleStore = SpecialPrice.store,
                      path: String = savedPath, key: String = Updater.publicKey) -> Bool {
        guard let rules = verified(data, signature: signature, key: key), store.offer(rules) else { return false }
        save(data, signature: signature, path: path)
        return true
    }
}
