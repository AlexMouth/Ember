import Foundation

/// Claude keeps a conversation in its cache for five minutes (one hour when asked). After a longer pause, the
/// next message writes the whole conversation again, at a much higher price than reading it from the cache.
enum CacheExpiry {
    /// Smaller conversations cost too little to be worth an alert.
    static let minContext = 50_000
    /// Least extra cost of the next message worth telling.
    static let minExtra = 0.20
    /// After this long past the expiry, the user has likely moved on.
    static let late: TimeInterval = 3600
    /// How many pauses already told are remembered.
    static let keep = 30

    /// How long the conversation stays in the cache.
    static func ttl(_ s: SessionInfo) -> TimeInterval { s.cacheHour == true ? 3600 : 300 }

    /// What sending the conversation again costs: read from the cache, or written again once it expired.
    struct Cost: Equatable {
        var cached: Double
        var rewrite: Double
        var extra: Double { rewrite - cached }
    }

    static func cost(_ s: SessionInfo, price: Price?) -> Cost? {
        guard let p = price, let context = s.context, context > 0 else { return nil }
        let m = Double(context) / 1_000_000
        return Cost(cached: m * p.cacheRead, rewrite: m * (s.cacheHour == true ? p.cacheWrite1h : p.cacheWrite))
    }

    /// The cost to tell, when the cache of a big Claude conversation just expired.
    static func due(_ s: SessionInfo, price: Price?, now: Date) -> Cost? {
        guard s.provider == "claude", (s.context ?? 0) >= minContext else { return nil }
        let pause = now.timeIntervalSince(s.last)
        guard pause >= ttl(s), pause < ttl(s) + late, let c = cost(s, price: price), c.extra >= minExtra else { return nil }
        return c
    }

    /// One alert per pause: a new message starts a new one.
    static func pauseID(_ s: SessionInfo) -> String { s.id + " " + String(Int(s.last.timeIntervalSince1970)) }

    static func sentence(_ s: SessionInfo, _ c: Cost) -> String {
        let ttlText: String = ttl(s) >= 3600 ? tr("1 h", "1 h") : tr("5 min", "5 min")
        let head: String = tr("Après \(ttlText) de pause, l'IA a oublié son cache : ton prochain message coûtera environ \(cents(c.rewrite)) au lieu de \(cents(c.cached)).",
                              "After a \(ttlText) pause, the AI dropped its cache: your next message will cost about \(cents(c.rewrite)) instead of \(cents(c.cached)).")
        let tip: String = tr(" Pour un autre sujet, ouvre plutôt une conversation neuve.", " For another topic, start a fresh conversation instead.")
        return head + tip
    }
}

extension Store {
    /// Tells once per pause when a big Claude conversation lost its cache.
    func checkCacheExpiry(now: Date = Date()) {
        guard cacheAlert else { return }
        let told = Set(cacheAlertSent.split(separator: "\n").map(String.init))
        let day = Day.string(now)
        for s in sessions where !told.contains(CacheExpiry.pauseID(s)) {
            guard let c = CacheExpiry.due(s, price: Pricing.shared.lookup(s.model)?.price(on: day), now: now) else { continue }
            let id = CacheExpiry.pauseID(s)
            let what: String = s.project.isEmpty ? providerName(s.provider) : tr("« \(s.project) »", "“\(s.project)”")
            alert(Notice(title: tr("Ember — cache expiré", "Ember — cache expired"),
                         body: what + " — " + CacheExpiry.sentence(s, c), id: "cache " + id, page: s.provider, session: s.id)) {
                let list = self.cacheAlertSent.split(separator: "\n").map(String.init) + [id]
                self.cacheAlertSent = list.suffix(CacheExpiry.keep).joined(separator: "\n")
            }
        }
    }
}
