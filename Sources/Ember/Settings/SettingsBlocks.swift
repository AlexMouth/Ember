import SwiftUI

/// System Settings–style icon: white glyph on a rounded colour tile.
struct SettingsIcon: View {
    let page: SettingsPage
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: page.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(page.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Rounded group of rows separated by hairlines, with an optional title and footnote.
struct SettingsGroup<Content: View, Accessory: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if title != nil || Accessory.self != EmptyView.self {
                HStack(alignment: .firstTextBaseline) {
                    if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                    Spacer()
                    accessory
                }
                .padding(.horizontal, 4)
            }
            _VariadicView.Tree(Divided()) { content }
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    struct Divided: _VariadicView_UnaryViewRoot {
        @MainActor func body(children: _VariadicView.Children) -> some View {
            let last = children.last?.id
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child
                    if child.id != last { Divider().padding(.leading, 14) }
                }
            }
        }
    }
}

extension SettingsGroup where Accessory == EmptyView {
    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, footer: footer, accessory: { EmptyView() }, content: content)
    }
}

/// One line of a group: optional symbol, title, explanation underneath, control on the right.
struct SettingsRow<Control: View>: View {
    var symbol: String? = nil
    var tint: Color = .secondary
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(tint).frame(width: 20)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(minHeight: 44)
    }
}

extension SettingsRow where Control == EmptyView {
    init(symbol: String? = nil, tint: Color = .secondary, title: String, detail: String? = nil) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail) { EmptyView() }
    }
}

private struct AdvancedOnly: ViewModifier {
    @AppStorage(SettingsLevel.preference) private var advanced = false
    func body(content: Content) -> some View {
        if advanced { content }
    }
}

extension View {
    /// Hides this group of settings unless « Avancé » is on.
    func advancedOnly() -> some View { modifier(AdvancedOnly()) }
}
