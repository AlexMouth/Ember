import Foundation

/// USD per million tokens.
struct Price: Codable, Equatable, Sendable {
    var input: Double
    var output: Double
    var cacheRead: Double
    var cacheWrite: Double

    /// Anthropic bills a cache write 1.25× the input price for 5 minutes and 2× for one hour. Derived from the
    /// 5-minute price rather than the input one, so it follows the user's own corrections.
    var cacheWrite1h: Double { cacheWrite * 1.6 }
}

/// Where a price comes from, in priority order.
enum PriceSource: String, Sendable {
    /// `pricing-overrides.json` in Application Support: the user's own corrections.
    case custom
    /// models.dev: bundled in `pricing.json`, then refreshed in `price-history.json`.
    case modelsDev
    /// `builtin` block of `pricing-fallbacks.json`, for models models.dev does not list.
    case builtin
}

struct PriceResult: Sendable {
    /// Every price known for the model, oldest first. Never empty.
    var dated: [DatedPrice]
    /// Today's price.
    var price: Price { dated.last!.price }
    func price(on day: String) -> Price { PriceBook.price(dated, on: day) ?? price }
    /// True when the exact model is unknown and a family fallback was used.
    var approximate: Bool
    var source: PriceSource = .modelsDev
    /// Table entry the price was read from (e.g. "anthropic/claude-sonnet-4-5").
    var key: String = ""
    /// Table entry of the model it is now billed as (see `SpecialPrice.billedAs`).
    var billedAs: String?
}

final class Pricing: @unchecked Sendable {
    static let shared = Pricing(historyPath: Paths.support + "/price-history.json")

    private struct Tables {
        var prices: [String: [DatedPrice]] = [:]
        var origin: [String: PriceSource] = [:]
        /// Family fallbacks for model names newer than the bundled table (from pricing-fallbacks.json).
        var families: [(match: String, ref: String)] = []
        /// What could not be read in `pricing-overrides.json`.
        var problems: [String] = []
    }

    private enum Saved { case absent, read, unreadable, invalid }

    private let bundle: Bundle
    let overridesPath: String?
    private let historyPath: String?
    /// False while the saved prices could not be read: writing now would lose them.
    private var loaded = false
    /// Tables merged meanwhile, each with its day, to merge again into the saved prices.
    private var pending: [(table: [String: Price], day: String)] = []
    private var book = PriceBook()
    private var tables = Tables()
    /// Changed with the tables: a lookup started before must not be memoized after.
    private var generation = 0
    /// Memoized lookups: the same few model names are priced thousands of times per refresh.
    private var memo: [String: PriceResult?] = [:]
    private let lock = NSLock()

    init(bundle: Bundle? = nil, overridesPath: String? = Paths.support + "/pricing-overrides.json",
         historyPath: String? = nil) {
        self.bundle = bundle ?? Bundle.module
        self.overridesPath = overridesPath
        self.historyPath = historyPath
        reload()
    }

    /// Re-reads every price file (after the user edited `pricing-overrides.json`).
    func reload() {
        lock.lock(); defer { lock.unlock() }
        load()
        if let (table, day) = Self.bundled(bundle) { merge(table, day: day) }
        rebuild()
    }

    /// Reads the saved prices, unless that is already done. They may become readable only later:
    /// the prices found meanwhile are then added to them. Call with the lock held.
    private func load() {
        guard !loaded else { return }
        let (read, state) = Self.readHistory(historyPath)
        guard state != .unreadable else { return }
        loaded = true
        if state == .read {
            book = read
            for (table, day) in pending { book.merge(table, day: day) }
        }
        pending = []
    }

    /// Call with the lock held.
    private func merge(_ table: [String: Price], day: String) {
        book.merge(table, day: day)
        guard !loaded else { return }
        pending.removeAll { $0.day == day }
        pending.append((table, day))
    }

    /// Call with the lock held.
    private func rebuild() {
        tables = Self.build(bundle: bundle, book: book, overridesPath: overridesPath)
        memo.removeAll()
        generation += 1
    }

    // MARK: price history

    /// When models.dev last answered, and the version it gave.
    var checked: (date: Date?, etag: String?) {
        lock.lock(); defer { lock.unlock() }
        return (book.checked, book.etag)
    }

    /// Takes in an answer from models.dev, then saves it. True when a price was added or changed.
    @discardableResult
    func apply(_ answer: PriceDownload.Answer, now: Date = Date()) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if case .failed = answer { return false }
        let before = book.prices
        load()
        switch answer {
        case .failed, .unchanged: break
        case .table(let table, let etag):
            merge(table, day: Day.string(now))
            book.etag = etag
        }
        book.checked = now
        let changed = book.prices != before
        if changed { rebuild() }
        save()
        return changed
    }

    /// Keeps today's bundled prices too: a later version of Ember will come with other ones.
    /// True when saved prices that could not be read before changed the known ones.
    @discardableResult
    func saveHistory() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let before = book.prices
        load()
        let changed = book.prices != before
        if changed { rebuild() }
        save()
        return changed
    }

    /// Call with the lock held. A file that cannot be read is left alone, an invalid one is set aside.
    private func save() {
        guard loaded, let historyPath else { return }
        let url = URL(fileURLWithPath: historyPath)
        let (onDisk, state) = Self.readHistory(historyPath)
        switch state {
        case .unreadable: return
        case .read where onDisk == book: return
        case .invalid:
            do { try FileManager.default.setAside(url, prefix: "price-history-illisible-") } catch { return }
        case .read, .absent: break
        }
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        try? enc.encode(book).write(to: url, options: .atomic)
    }

    private static func readHistory(_ path: String?) -> (PriceBook, Saved) {
        guard let path, FileManager.default.fileExists(atPath: path) else { return (PriceBook(), .absent) }
        guard let data = FileManager.default.contents(atPath: path) else { return (PriceBook(), .unreadable) }
        guard let b = try? JSONDecoder().decode(PriceBook.self, from: data),
              b.prices.values.allSatisfy({ !$0.isEmpty }) else { return (PriceBook(), .invalid) }
        return (b, .read)
    }

    /// Prices shipped with Ember, and the day they were read on models.dev (`_date`).
    private static func bundled(_ bundle: Bundle) -> (table: [String: Price], day: String)? {
        guard let url = bundle.url(forResource: "pricing", withExtension: "json"), let data = try? Data(contentsOf: url),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (raw.compactMapValues(price), raw["_date"] as? String ?? "")
    }

    /// What could not be read in `pricing-overrides.json`: its other prices are used.
    var problems: [String] {
        lock.lock(); defer { lock.unlock() }
        return tables.problems
    }

    /// Number of models in each source, for the Settings legend.
    var counts: [PriceSource: Int] {
        lock.lock(); defer { lock.unlock() }
        return tables.origin.values.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    private static func build(bundle: Bundle, book: PriceBook, overridesPath: String?) -> Tables {
        var t = Tables()
        if let url = bundle.url(forResource: "pricing-fallbacks", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for pair in raw["families"] as? [[String]] ?? [] where pair.count == 2 { t.families.append((pair[0], pair[1])) }
            load(raw["builtin"], into: &t, source: .builtin)
        }
        for (k, v) in book.prices { t.prices[k] = v; t.origin[k] = .modelsDev }
        if let overridesPath, FileManager.default.fileExists(atPath: overridesPath) {
            if let data = FileManager.default.contents(atPath: overridesPath) {
                load(try? JSONSerialization.jsonObject(with: data), into: &t, source: .custom)
            } else {
                t.problems = [tr("Le fichier ne peut pas être ouvert : aucun prix personnalisé n'est utilisé.", "The file can't be opened: no custom price is used.")]
            }
        }
        return t
    }

    /// Four finite prices, none of them negative. `true` and `false` are numbers for Foundation, not here.
    static func price(_ raw: Any) -> Price? {
        guard let raw = raw as? [NSNumber], raw.count == 4, !raw.contains(where: { CFGetTypeID($0) == CFBooleanGetTypeID() })
        else { return nil }
        let v = raw.map(\.doubleValue)
        guard v.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return Price(input: v[0], output: v[1], cacheRead: v[2], cacheWrite: v[3])
    }

    private static func load(_ raw: Any?, into t: inout Tables, source: PriceSource) {
        guard let raw = raw as? [String: Any] else {
            if source == .custom { t.problems = [tr("Le fichier n'est pas un JSON valide : aucun prix personnalisé n'est utilisé.", "The file isn't valid JSON: no custom price is used.")] }
            return
        }
        for (k, v) in raw.sorted(by: { $0.key < $1.key }) {
            guard let price = price(v) else {
                if source == .custom { t.problems.append(tr("« \(k) » ignoré : il faut 4 prix positifs ou nuls.", "“\(k)” ignored: it needs 4 prices, positive or zero.")) }
                continue
            }
            let key = source == .custom ? k.lowercased() : k
            t.prices[key] = [DatedPrice(from: "", price: price)]  // the user's own prices apply to every day
            t.origin[key] = source
        }
    }

    static func normalize(_ s: String) -> String {
        var m = s.lowercased()
        if let r = m.range(of: "-20[0-9]{6}$", options: .regularExpression) { m.removeSubrange(r) }
        return m.replacingOccurrences(of: "[1m]", with: "")
    }

    func lookup(_ model: String) -> PriceResult? {
        lock.lock()
        if let hit = memo[model] { lock.unlock(); return hit }
        let t = tables, g = generation
        lock.unlock()
        let r = resolve(model, in: t)
        lock.lock(); if g == generation { memo[model] = .some(r) }; lock.unlock()
        return r
    }

    private func resolve(_ model: String, in t: Tables) -> PriceResult? {
        let m = Self.normalize(model)
        if m.isEmpty || m == "<synthetic>" { return nil }
        func hit(_ k: String, approximate: Bool = false) -> PriceResult {
            var r = PriceResult(dated: t.prices[k]!, approximate: approximate, source: t.origin[k] ?? .modelsDev, key: k)
            // Neither the user's own prices nor the price lent to a similar model follow the change.
            if !approximate, r.source != .custom, let other = SpecialPrice.billedAs[k], let prices = t.prices[other.key] {
                r.dated = SpecialPrice.join(r.dated, prices, from: other.from)
                r.billedAs = other.key
            }
            return r
        }
        let dotted = m.replacingOccurrences(of: "-", with: ".")
        let candidates = [m, "anthropic/\(m)", "openai/\(m)", "google/\(m)", "anthropic-\(m)", "openrouter/\(m)", dotted, "mistral/" + MistralID.short(m)]
        for c in candidates where t.prices[c] != nil { return hit(c) }
        // Same name after the vendor prefix (sorted so the pick is deterministic).
        if let k = t.prices.keys.filter({ $0.hasSuffix("/" + m) || $0.hasSuffix("--" + m) }).min() { return hit(k) }
        if m.contains("mistral") { return nil }  // "flash" would lend it a Gemini price
        for f in t.families where m.contains(f.match) {
            if let k = t.prices[f.ref] != nil ? f.ref : t.prices.keys.filter({ $0.contains(f.match) }).min() {
                return hit(k, approximate: true)
            }
        }
        return nil
    }

    /// Uses the price in force on the record's day, raised for its long or fast requests (see `SpecialPrice`).
    func cost(_ r: UsageRecord) -> Double { cost(r, at: nil) }

    /// Same, at `price` instead of the one in force on the record's day (to compare two prices).
    func cost(_ r: UsageRecord, at price: Price?) -> Double {
        // Subscription / local models without a price list count as 0.
        guard let res = lookup(r.model) else { return 0 }
        let p = price ?? res.price(on: r.day)
        let x = r.extra.flatMap { SpecialPrice.applies(to: res) ? $0 : nil } ?? ExtraTokens()
        return ((Double(r.input) + x.input) * p.input + (Double(r.output) + x.output) * p.output
            + (Double(r.cacheRead) + x.cacheRead) * p.cacheRead
            + (Double(r.cacheWrite - r.cacheWrite1h) + x.cacheWrite) * p.cacheWrite
            + (Double(r.cacheWrite1h) + x.cacheWrite1h) * p.cacheWrite1h) / 1_000_000
            + SpecialPrice.searchCost(x, key: res.key)
    }

    func isApproximate(_ model: String) -> Bool { lookup(model)?.approximate ?? false }

    /// Creates `pricing-overrides.json` with an example entry if it does not exist yet.
    @discardableResult
    func ensureOverridesFile() -> URL? {
        guard let f = overridesPath else { return nil }
        if !FileManager.default.fileExists(atPath: f) {
            try? "{\n  \"mon-modele\": [3.0, 15.0, 0.3, 3.75]\n}\n".write(toFile: f, atomically: true, encoding: .utf8)
        }
        return URL(fileURLWithPath: f)
    }
}

enum Paths {
    /// ~/Library/Application Support/Ember, created once.
    static let support: String = {
        let p = home + "/Library/Application Support/Ember"
        try? FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }()
}
