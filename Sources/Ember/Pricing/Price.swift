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
