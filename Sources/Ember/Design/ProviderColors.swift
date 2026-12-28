import SwiftUI

/// One fixed color per AI, the same everywhere. Green and red stay for status.
let providerColors: [String: Color] = [
    "claude": Palette.claude.color, "codex": Palette.codex.color, "gemini": Palette.gemini.color,
    "kiro": Palette.kiro.color, "cursor": Palette.cursor.color, "mistral": Palette.mistral.color,
]

func color(for provider: String) -> Color { providerColors[provider] ?? EmberTokens.Colors.quiet }

/// Colours of a gauge or a curve of this AI: Claude has the app's own warm blend.
func gaugeColors(for provider: String, hot: Bool = false) -> [Color] {
    provider == "claude" ? (hot ? EmberTokens.Colors.hotGauge : EmberTokens.Colors.gauge) : [color(for: provider), color(for: provider)]
}
