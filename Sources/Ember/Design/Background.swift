import SwiftUI

struct InPopoverKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var inPopover: Bool {
        get { self[InPopoverKey.self] }
        set { self[InPopoverKey.self] = newValue }
    }
}

/// Soft ember-coloured light behind the content: glass needs something to refract.
struct AmbientBackground: View {
    var strength: Double = 1
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if !reduceTransparency && contrast != .increased { GeometryReader { g in
                let w = g.size.width, h = g.size.height
                blob(.orange, 0.42 * strength, w * 0.8, x: -w * 0.3, y: -h * 0.25)
                blob(.pink, 0.28 * strength, w * 0.7, x: w * 0.5, y: h * 0.05)
                blob(.indigo, 0.30 * strength, w * 0.8, x: w * 0.05, y: h * 0.7)
            } }
        }
        .clipped().ignoresSafeArea()
    }
}

/// A soft colour blob. A radial gradient is far cheaper to composite than a blurred circle.
private func blob(_ c: Color, _ o: Double, _ d: CGFloat, x: CGFloat, y: CGFloat) -> some View {
    Circle().fill(RadialGradient(colors: [c.opacity(o), c.opacity(0)], center: .center, startRadius: 0, endRadius: d * 0.75))
        .frame(width: d * 1.5).offset(x: x - d * 0.25, y: y - d * 0.25)
}
