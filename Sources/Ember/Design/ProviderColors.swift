import SwiftUI

/// One fixed color per AI, the same everywhere. Green, red and orange-as-warning stay for status,
/// so no AI but Claude (the app's own orange) gets a status-like hue.
let providerColors: [String: Color] = [
    "claude": .orange, "codex": .teal, "gemini": .indigo, "kiro": .purple, "cursor": .pink, "mistral": .blue,
]

func color(for provider: String) -> Color { providerColors[provider] ?? .gray }
