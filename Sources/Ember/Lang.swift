import Foundation

/// The app speaks French or English, whichever comes first in the Mac's languages
/// (or Ember's own language, set in System Settings > General > Language & Region > Applications).
enum Lang {
    static let french: Bool = {
        // Tests and debugging can force it: EMBER_LANG=fr or en.
        if let forced = ProcessInfo.processInfo.environment["EMBER_LANG"], !forced.isEmpty {
            return forced.hasPrefix("fr")
        }
        return Bundle.preferredLocalizations(from: ["en", "fr"]).first == "fr"
    }()

    /// For dates written with a fixed pattern.
    /// French puts a space before the percent sign, English does not.
    static var percent: String { french ? " %" : "%" }
    static var locale: Locale { Locale(identifier: french ? "fr_FR" : "en_US") }
}

/// The text in the app's language. Both are written in full, side by side, so neither can fall behind.
func tr(_ fr: String, _ en: String) -> String { Lang.french ? fr : en }

/// A whole percentage, written the way the language does.
func pct(_ v: Double) -> String { String(format: "%.0f", v) + Lang.percent }
