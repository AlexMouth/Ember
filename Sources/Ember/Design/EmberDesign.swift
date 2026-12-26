import SwiftUI

/// The sizes, spacings and fonts every screen shares. Colours are in `EmberColors.swift`.
enum EmberTokens {
    static let cardRadius: CGFloat = 14
    static let heroRadius: CGFloat = 20
    /// Smaller surfaces: a card inside a card, a compact row.
    static let cornerRadius: CGFloat = 12
    static let cardPadding = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
    static let sectionSpacing: CGFloat = 20

    enum Typography {
        static let heroNumber = Font.system(size: 34, weight: .semibold, design: .rounded)
        static let cardTitle = Font.callout.weight(.semibold)
        static let body = Font.callout
        // A font carries no colour: `emberCaption()` and `emberCaption2()` add the right one.
        static let caption = Font.caption
        static let caption2 = Font.caption2
    }
}

/// Native-feeling grouped surface: glass or system control background, hairline border, continuous corners.
struct CardStyle: ViewModifier {
    var radius: CGFloat = EmberTokens.cardRadius
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if reduceTransparency || contrast == .increased || SnapshotMode.solidCards {
            // Solid surface with a defined border: no glass, nothing shows through.
            content
                .background((tint ?? .clear).opacity(0.12), in: shape)
                .background(EmberTokens.Colors.surface, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.15), lineWidth: contrast == .increased ? 1 : 0.5))
        } else if #available(macOS 26, *) {
            // Liquid Glass surface, lightly tinted so it refracts the ambient backdrop.
            content.glassEffect(tint.map { .regular.tint($0.opacity(0.16)) } ?? .regular, in: shape)
        } else {
            content
                .background((tint ?? .primary).opacity(tint == nil ? 0.06 : 0.1), in: shape)
                .background(.thinMaterial, in: shape)
                .overlay(shape.strokeBorder(EmberTokens.Colors.divider, lineWidth: 0.5))
        }
    }
}

final class AppearFlag: ObservableObject { @Published var shown = false }

/// Cards fade in and rise a few points the first time they show, unless motion is reduced.
struct CardAppear: ViewModifier {
    @StateObject private var flag = AppearFlag()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hidden = !flag.shown && !reduceMotion && !SnapshotMode.on
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? 6 : 0)
            .onAppear {
                guard !flag.shown else { return }
                if reduceMotion { flag.shown = true } else { withAnimation(.easeOut(duration: 0.28)) { flag.shown = true } }
            }
    }
}

struct RollingNumber: ViewModifier {
    let value: String
    /// The figure behind the text, when there is one: digits then roll up when it grows and down when it shrinks.
    var amount: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : amount.map { .numericText(value: $0) } ?? .numericText())
            .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: value)
    }
}

extension View {
    @ViewBuilder func emberProminent() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }
    @ViewBuilder func emberGlass() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }

    /// The one card surface of the app: glass (or a solid fill when transparency is reduced) that fades in once.
    func emberCard(radius: CGFloat = EmberTokens.cardRadius, tint: Color? = nil) -> some View {
        modifier(CardStyle(radius: radius, tint: tint)).modifier(CardAppear())
    }

    /// A card with this view as its header and `content` below it.
    func emberSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            self
            content()
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }

    /// The large surface at the head of a page or of the popover, washed with its colour.
    func emberHero(tint: Color = EmberTokens.Colors.accent, radius: CGFloat = EmberTokens.heroRadius) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .emberCard(radius: radius)
    }

    /// Small secondary text under a figure or next to a title.
    func emberCaption() -> some View { font(EmberTokens.Typography.caption).foregroundStyle(.secondary) }
    /// The quietest text: footnotes and units.
    func emberCaption2() -> some View { font(EmberTokens.Typography.caption2).foregroundStyle(.tertiary) }

    /// A figure that rolls to its new value instead of jumping, unless motion is reduced.
    func rollingNumber(_ value: String, amount: Double? = nil) -> some View { modifier(RollingNumber(value: value, amount: amount)) }

    /// Groups nearby glass surfaces so they blend and render in one pass.
    @ViewBuilder func glassGroup(spacing: CGFloat = 12) -> some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { self } } else { self }
    }
}
