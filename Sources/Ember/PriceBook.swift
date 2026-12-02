import Foundation

/// A price and the local day it applies from. The oldest one known has no day: it also covers everything before.
struct DatedPrice: Codable, Equatable, Sendable {
    var from: String  // yyyy-MM-dd, or "" for the oldest
    var price: Price
}

/// Public prices over time. A new price never changes the cost of past usage, and a model
/// models.dev no longer lists keeps its last price.
struct PriceBook: Codable, Equatable, Sendable {
    /// Day of the newest table merged here.
    var day = ""
    /// When models.dev last answered, and the version it gave.
    var checked: Date?
    var etag: String?
    var prices: [String: [DatedPrice]] = [:]

    /// Adds the prices seen on `day`. A table older than the book only fills in missing models.
    mutating func merge(_ table: [String: Price], day new: String) {
        for (model, price) in table {
            guard var known = prices[model], let last = known.last else {
                prices[model] = [DatedPrice(from: "", price: price)]
                continue
            }
            guard new > day || (new == day && last.from == day), last.price != price else { continue }
            // Far more often a mistake in the table than a paid model made free.
            if price.isFree && !last.price.isFree { continue }
            if last.from == new { known.removeLast() }  // corrected the same day
            if known.last?.price != price { known.append(DatedPrice(from: new, price: price)) }
            prices[model] = known
        }
        day = max(day, new)
    }

    /// Price in force on `day`; the current one when the day is unknown.
    static func price(_ known: [DatedPrice], on day: String) -> Price? {
        day.isEmpty ? known.last?.price : (known.last { $0.from <= day } ?? known.first)?.price
    }

    /// Makers whose models are priced, named as on models.dev: resellers have their own prices.
    static let makers = ["alibaba", "anthropic", "deepseek", "google", "mistral", "moonshotai", "openai", "xai", "zai"]

    /// Reads models.dev's `api.json`. Nil unless it lists prices for the three main makers, so an error page
    /// or a new format never replaces anything.
    static func parse(_ data: Data) -> [String: Price]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out: [String: Price] = [:]
        var found: Set<String> = []
        for maker in makers {
            let models = (root[maker] as? [String: Any])?["models"] as? [String: Any] ?? [:]
            for (id, model) in models {
                guard let cost = (model as? [String: Any])?["cost"] as? [String: Any],
                      let input = cost["input"], let output = cost["output"],
                      let p = Pricing.price([input, output, cost["cache_read"] ?? 0, cost["cache_write"] ?? 0]),
                      max(p.input, p.output, p.cacheRead, p.cacheWrite) <= 10_000
                else { continue }
                out["\(maker)/\(id)".lowercased()] = p
                found.insert(maker)
            }
        }
        return found.isSuperset(of: ["anthropic", "openai", "google"]) ? out : nil
    }
}

extension Price {
    var isFree: Bool { input == 0 && output == 0 && cacheRead == 0 && cacheWrite == 0 }
}

/// Asks models.dev for its prices. Nothing about the user or their usage is sent.
enum PriceDownload {
    enum Answer: Sendable {
        case unchanged
        case table([String: Price], etag: String?)
        case failed(String)
    }

    static let url = URL(string: "https://models.dev/api.json")!
    static let maxBytes = 40_000_000  // 6.6 MB in December 2026
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil  // a cached copy would hide "304 Not Modified"
        return URLSession(configuration: c)
    }()

    static func fetch(etag: String?) async -> Answer {
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        do {
            let (data, response) = try await session.data(for: req)
            let http = response as? HTTPURLResponse
            return read(data, status: http?.statusCode ?? 0, etag: http?.value(forHTTPHeaderField: "ETag"))
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func read(_ data: Data, status: Int, etag: String?) -> Answer {
        if status == 304 { return .unchanged }
        guard status == 200 else { return .failed(tr("models.dev a répondu par une erreur (\(status)).", "models.dev answered with an error (\(status)).")) }
        guard data.count <= maxBytes, let table = PriceBook.parse(data)
        else { return .failed(tr("La réponse de models.dev n'est pas lisible.", "The models.dev answer can't be read.")) }
        return .table(table, etag: etag)
    }
}
