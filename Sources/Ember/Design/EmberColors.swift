import SwiftUI

extension EmberTokens {
    /// Colours by meaning. The system ones adapt on their own to light, dark and increased contrast.
    enum Colors {
        static let surface = Color(nsColor: .controlBackgroundColor)
        static let surfaceTint = Color.orange.opacity(0.08)
        static let divider = Color.primary.opacity(0.08)
        /// The app's own orange. Same hue as `warning`, another meaning: it never says something is wrong.
        static let accent = Color.orange
        static let success = Color.green
        static let warning = Color.orange
        static let danger = Color.red
        static let info = Color.blue
    }
}
