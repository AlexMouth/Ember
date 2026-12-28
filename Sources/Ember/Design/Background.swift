import SwiftUI

struct InPopoverKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var inPopover: Bool {
        get { self[InPopoverKey.self] }
        set { self[InPopoverKey.self] = newValue }
    }
}

/// The sky behind every page: dawn in light mode, dusk in dark mode, with the sun on the horizon.
struct AmbientBackground: View {
    /// The small window has its own, calmer sky.
    var popover = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if SnapshotMode.reduced(reduceTransparency) || contrast == .increased {
                Palette.base.color
            } else if popover {
                LinearGradient(stops: stops(Palette.popoverSky, at: [0, 0.5, 1]), startPoint: .top, endPoint: .bottom)
            } else {
                GeometryReader { g in
                    let dark = scheme == .dark
                    ZStack {
                        LinearGradient(stops: stops(Palette.sky, at: dark ? [0, 0.42, 0.78, 1] : [0, 0.34, 0.66, 1]),
                                       startPoint: dark ? UnitPoint(x: 0.44, y: 0) : UnitPoint(x: 0.2, y: 0),
                                       endPoint: dark ? UnitPoint(x: 0.56, y: 1) : UnitPoint(x: 0.8, y: 1))
                        Ellipse()
                            .fill(RadialGradient(colors: [Palette.sun.color, Palette.sun.color.opacity(0)], center: .center,
                                                 startRadius: 0, endRadius: g.size.width * 0.42))
                            .frame(width: g.size.width * 0.9, height: g.size.width * 0.9)
                            .scaleEffect(x: 1, y: 0.45)
                            .position(x: g.size.width * (dark ? 0.62 : 0.86), y: dark ? g.size.height * 1.06 : 0)
                    }
                }
            }
        }
        .clipped().ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func stops(_ tones: [Tone], at places: [CGFloat]) -> [Gradient.Stop] {
        zip(tones, places).map { Gradient.Stop(color: $0.0.color, location: $0.1) }
    }
}
