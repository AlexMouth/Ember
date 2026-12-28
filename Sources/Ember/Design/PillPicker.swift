import SwiftUI

/// A few choices side by side in one rounded bar; the one picked is filled.
struct PillPicker<Value: Hashable>: View {
    let title: String
    let options: [Value]
    @Binding var selection: Value
    var compact = false
    let name: (Value) -> String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                let shape = RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                Button { selection = o } label: {
                    Text(name(o)).font((compact ? Font.caption : .callout).weight(.semibold)).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Palette.buttonText.color : EmberTokens.Colors.ink)
                        .padding(.horizontal, compact ? 9 : 12).frame(height: compact ? 22 : 30)
                        .background(on ? Palette.button.color : .clear, in: shape)
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(compact ? 3 : 4)
        .background(Palette.inner.color, in: RoundedRectangle(cornerRadius: compact ? 11 : 14, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}
