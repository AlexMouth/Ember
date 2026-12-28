import SwiftUI

extension EmberTokens {
    /// Colours by meaning, each one light and dark (see `Palette`).
    enum Colors {
        static let ink = Palette.ink.color
        static let muted = Palette.muted.color
        static let faint = Palette.faint.color
        static let panel = Palette.panel.color
        static let inner = Palette.inner.color
        static let track = Palette.track.color
        /// Drawn but not in the foreground: past days, something off.
        static let quiet = Palette.quiet.color
        static let divider = Palette.track.color
        /// The app's own orange: it never says something is wrong.
        static let accent = Palette.accent.color
        static let success = Palette.success.color
        static let successBack = Palette.successBack.color
        static let warning = Palette.warning.color
        static let danger = Palette.danger.color
        static let alertBack = Palette.alertBack.color
        static let info = Palette.info.color
        /// The strongest orange: a curve that falls too fast, the dearest hour.
        static let hot = Palette.hot.color
        static let gauge = [Palette.gaugeStart.color, Palette.gaugeEnd.color]
        static let hotGauge = [Palette.gaugeStart.color, Palette.hot.color]
    }
}

private struct EmberInk: ViewModifier {
    func body(content: Content) -> some View {
        // The three levels are what `.primary`, `.secondary` and `.tertiary` give in every view below.
        content.foregroundStyle(EmberTokens.Colors.ink, EmberTokens.Colors.muted, EmberTokens.Colors.faint)
            .tint(EmberTokens.Colors.accent)
    }
}

extension View {
    /// The text colours of the app, at the root of each window, sheet and bubble.
    func emberInk() -> some View { modifier(EmberInk()) }

    /// A sheet or a bubble: the text colours over a plain panel.
    func emberSheet() -> some View { emberInk().background(EmberTokens.Colors.panel.ignoresSafeArea()) }
}
