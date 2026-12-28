import SwiftUI

struct Badge: View {
    let text: String
    let good: Bool
    var spoken: String? = nil  // full wording, when `text` is shortened
    var body: some View {
        Text(text).font(.caption.weight(.semibold)).lineLimit(1).fixedSize()
            .foregroundStyle(good ? EmberTokens.Colors.success : EmberTokens.Colors.danger)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(good ? EmberTokens.Colors.successBack : EmberTokens.Colors.alertBack, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken ?? text)
    }
}
