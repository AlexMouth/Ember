import SwiftUI

/// A card of rows separated by hairlines, with an optional title and footnote inside it.
struct SettingsGroup<Content: View, Accessory: View>: View {
    var title: String? = nil
    var footer: String? = nil
    /// No line on top for an accessory that has nothing to show.
    var headless = false
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !headless && (title != nil || Accessory.self != EmptyView.self) {
                HStack(alignment: .firstTextBaseline) {
                    if let title { Text(title).font(EmberTokens.Typography.cardTitle).accessibilityAddTraits(.isHeader) }
                    Spacer()
                    accessory
                }
                .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 8)
            }
            _VariadicView.Tree(Divided()) { content }.padding(.horizontal, 8)
            if let footer {
                Text(footer).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 10)
            }
        }
        .padding(.vertical, title == nil ? 6 : 0).padding(.bottom, title == nil ? 0 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }

    struct Divided: _VariadicView_UnaryViewRoot {
        @MainActor func body(children: _VariadicView.Children) -> some View {
            let last = children.last?.id
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child
                    if child.id != last { Hairline().padding(.horizontal, 14) }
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
    var tint: Color = EmberTokens.Colors.muted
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
                Text(title).fontWeight(.medium)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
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
    init(symbol: String? = nil, tint: Color = EmberTokens.Colors.muted, title: String, detail: String? = nil) {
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
