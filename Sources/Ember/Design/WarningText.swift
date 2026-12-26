import SwiftUI

/// Something went wrong, said in place.
struct WarningText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(EmberTokens.Colors.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}
