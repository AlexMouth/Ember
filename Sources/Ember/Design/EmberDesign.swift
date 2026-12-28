import SwiftUI

/// The sizes, spacings and fonts every screen shares. Colours are in `EmberColors.swift`.
enum EmberTokens {
    static let cardRadius: CGFloat = 24
    /// Smaller surfaces: a card inside a card, a card of the small window.
    static let cornerRadius: CGFloat = 18
    /// Buttons, fields and rows.
    static let controlRadius: CGFloat = 12
    static let cardPadding = EdgeInsets(top: 20, leading: 22, bottom: 22, trailing: 22)
    static let popoverPadding = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
    static let sectionSpacing: CGFloat = 18

    enum Typography {
        static let verdict = Font.ember(28)
        static let heroNumber = Font.ember(38)
        static let cardTitle = Font.ember(16, bold: true)
        static let body = Font.callout
        // A font carries no colour: `emberCaption()` and `emberCaption2()` add the right one.
        static let caption = Font.caption
        static let caption2 = Font.caption2
    }
}

struct InsideCardKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True below a card: another card there is a lighter surface, without a shadow of its own.
    var insideCard: Bool {
        get { self[InsideCardKey.self] }
        set { self[InsideCardKey.self] = newValue }
    }
}

/// A sheet of frosted glass over the sky: pale fill, thin bright edge, soft shadow.
struct CardStyle: ViewModifier {
    var radius: CGFloat = EmberTokens.cardRadius
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.insideCard) private var inside
    @Environment(\.inPopover) private var inPopover

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let strong = contrast == .increased
        content
            .environment(\.insideCard, true)
            .background((tint ?? .clear).opacity(0.14), in: shape)
            .background {
                if inside {
                    shape.fill(Palette.inner.color)
                } else if SnapshotMode.reduced(reduceTransparency) || strong {
                    // Solid surface with a defined border: nothing shows through.
                    shape.fill(Palette.panel.color)
                } else {
                    if !inPopover { CardShadow(radius: radius) }
                    shape.fill(Palette.card.color)
                }
            }
            .overlay {
                if strong { shape.strokeBorder(EmberTokens.Colors.ink.opacity(0.45), lineWidth: 1) }
                else if !inside { shape.strokeBorder(Palette.cardLine.color, lineWidth: 1) }
            }
    }
}

/// The shadow alone, cut out where the card is: a card lets the sky through, and would show its own shadow.
private struct CardShadow: View {
    let radius: CGFloat
    private static let room: CGFloat = 44

    var body: some View {
        Canvas { ctx, size in
            let card = CGRect(origin: .zero, size: size).insetBy(dx: Self.room, dy: Self.room)
            ctx.clip(to: Path(roundedRect: card, cornerRadius: radius, style: .continuous), options: .inverse)
            ctx.addFilter(.shadow(color: Palette.shadow.color, radius: 14, x: 0, y: 14, options: .shadowOnly))
            ctx.fill(Path(roundedRect: card.insetBy(dx: 12, dy: 8), cornerRadius: radius, style: .continuous), with: .color(.black))
        }
        .padding(-Self.room)
        .allowsHitTesting(false).accessibilityHidden(true)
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

/// The buttons of the app: a dark one for the main action, pale ones for the rest.
struct EmberButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Face(prominent: prominent, configuration: configuration) }

    private struct Face: View {
        let prominent: Bool
        let configuration: Configuration
        @Environment(\.controlSize) private var size
        @Environment(\.isEnabled) private var enabled
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let large = size == .large, small = size == .small || size == .mini
            let shape = RoundedRectangle(cornerRadius: large ? 14 : small ? 8 : 10, style: .continuous)
            configuration.label
                .font(large ? .body.weight(.semibold) : small ? .caption.weight(.semibold) : .callout.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(prominent ? Palette.buttonText.color : EmberTokens.Colors.ink)
                .padding(.horizontal, large ? 16 : small ? 9 : 12).padding(.vertical, large ? 10 : small ? 4 : 6)
                .background(prominent ? Palette.button.color : Palette.softButton.color, in: shape)
                .overlay { if contrast == .increased { shape.strokeBorder(EmberTokens.Colors.ink.opacity(0.6)) } }
                .contentShape(shape)
                .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

struct EmberFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.textFieldStyle(.plain)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(EmberTokens.Colors.inner, in: shape)
            .overlay(shape.strokeBorder(EmberTokens.Colors.track))
    }
}

extension View {
    func emberProminent() -> some View { buttonStyle(EmberButtonStyle(prominent: true)) }
    func emberSoft() -> some View { buttonStyle(EmberButtonStyle()) }

    /// A field to type in: the system's own is black in dark mode.
    func emberField() -> some View { textFieldStyle(EmberFieldStyle()) }

    /// The one card surface of the app, which fades in once.
    func emberCard(radius: CGFloat = EmberTokens.cardRadius, tint: Color? = nil) -> some View {
        modifier(CardStyle(radius: radius, tint: tint)).modifier(CardAppear())
    }

    /// A card with this view as its header and `content` below it. Side by side, cards share the height of the tallest.
    func emberSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            self
            content()
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .emberCard()
    }

    /// Something to act on, inside a card.
    func emberAlertBox() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(EmberTokens.Colors.alertBack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Small secondary text under a figure or next to a title.
    func emberCaption() -> some View { font(EmberTokens.Typography.caption).foregroundStyle(EmberTokens.Colors.muted) }
    /// The quietest text: footnotes and units.
    func emberCaption2() -> some View { font(EmberTokens.Typography.caption2).foregroundStyle(EmberTokens.Colors.faint) }

    /// A figure that rolls to its new value instead of jumping, unless motion is reduced.
    func rollingNumber(_ value: String, amount: Double? = nil) -> some View { modifier(RollingNumber(value: value, amount: amount)) }
}
