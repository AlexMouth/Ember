import AppKit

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

    /// The language picked in Ember's settings. Kept where macOS keeps an app's own language
    /// (the same as System Settings > General > Language & Region > Applications), read at launch.
    enum Choice: String, CaseIterable, Identifiable {
        case system, fr, en
        var id: String { rawValue }
        /// Each language is named in itself, so that it can be found whatever the app's language.
        var title: String {
            switch self {
            case .system: return tr("Langue du Mac", "Mac language")
            case .fr: return "Français"
            case .en: return "English"
            }
        }
    }

    private static let key = "AppleLanguages"

    static var choice: Choice {
        get {
            // Only Ember's own setting, not the Mac's list of languages.
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0)?[key] as? [String] }
            switch own?.first?.prefix(2) {
            case "fr": return .fr
            case "en": return .en
            default: return .system
            }
        }
        set {
            if newValue == .system { UserDefaults.standard.removeObject(forKey: key) }
            else { UserDefaults.standard.set([newValue.rawValue], forKey: key) }
        }
    }

    /// The choice the running app started with: a different one needs a relaunch.
    static let launchChoice = choice

    /// Starts Ember again once this one has quit.
    @MainActor static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"", "sh",
                       String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do { try p.run() } catch { return }
        NSApp.terminate(nil)
    }
}

/// The text in the app's language. Both are written in full, side by side, so neither can fall behind.
func tr(_ fr: String, _ en: String) -> String { Lang.french ? fr : en }

/// A whole percentage, written the way the language does.
func pct(_ v: Double) -> String { String(format: "%.0f", v) + Lang.percent }

/// Like `pct`, but a small share that would round to 0 is not shown as nothing.
func smallPct(_ v: Double, short: Bool = false) -> String {
    v > 0 && v < 0.5 ? (short ? "< " : tr("moins de ", "less than ")) + pct(1) : pct(v)
}
