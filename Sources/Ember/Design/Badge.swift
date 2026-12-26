import SwiftUI

struct Badge: View {
    let text: String
    let good: Bool
    var spoken: String? = nil  // full wording, when `text` is shortened
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(good ? EmberTokens.Colors.success : EmberTokens.Colors.danger).frame(width: 6, height: 6)
            Text(text).font(.caption.weight(.semibold)).foregroundStyle(good ? EmberTokens.Colors.success : EmberTokens.Colors.danger).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((good ? EmberTokens.Colors.success : EmberTokens.Colors.danger).opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken ?? text)
    }
}
