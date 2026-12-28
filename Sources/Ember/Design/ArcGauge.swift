import SwiftUI

/// Where things sit on a half circle: 0 at its left end, 1 at its right end.
enum ArcMath {
    static func radius(in rect: CGRect, line: CGFloat, margin: CGFloat) -> CGFloat {
        max(0, min(rect.width / 2, rect.height) - line / 2 - margin)
    }
    static func point(_ f: Double, center: CGPoint, radius: CGFloat) -> CGPoint {
        let a = Double.pi * (1 + min(max(f, 0), 1))
        return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
    }
}

/// Room left around the arc for the mark that sticks out.
private let arcMargin: CGFloat = 7

private struct Arc: Shape {
    var to: Double
    let line: CGFloat
    var animatableData: Double { get { to } set { to = newValue } }
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.maxY - line / 2)
        return Path { $0.addRelativeArc(center: c, radius: ArcMath.radius(in: rect, line: line, margin: arcMargin), startAngle: .degrees(180), delta: .degrees(180 * min(max(to, 0), 1))) }
    }
}

private struct ArcDot: Shape {
    var at: Double
    let line: CGFloat
    let size: CGFloat
    var animatableData: Double { get { at } set { at = newValue } }
    func path(in rect: CGRect) -> Path {
        let p = ArcMath.point(at, center: CGPoint(x: rect.midX, y: rect.maxY - line / 2), radius: ArcMath.radius(in: rect, line: line, margin: arcMargin))
        return Path(ellipseIn: CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size))
    }
}

private struct ArcMark: Shape {
    let at: Double
    let line: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.maxY - line / 2), r = ArcMath.radius(in: rect, line: line, margin: arcMargin)
        return Path {
            $0.move(to: ArcMath.point(at, center: c, radius: r - line / 2 - 4))
            $0.addLine(to: ArcMath.point(at, center: c, radius: r + line / 2 + 5))
        }
    }
}

/// What is left of a quota: a half circle, a dot at the level, a line where an even pace would be.
struct ArcGauge: View {
    /// Percent left, nil when unknown.
    let left: Double?
    /// Percent an even pace would leave now.
    var pace: Double? = nil
    var colors: [Color] = EmberTokens.Colors.gauge
    /// The level is a guess: paler, with "≈".
    var guess = false
    var width: CGFloat = 180
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = width * 0.088, f = (left ?? 0) / 100
        let number = left.map { (guess ? "≈ " : "") + String(format: "%.0f", $0) } ?? "—"
        ZStack(alignment: .bottom) {
            ZStack {
                Arc(to: 1, line: line).stroke(EmberTokens.Colors.track, style: StrokeStyle(lineWidth: line, lineCap: .round))
                if left != nil {
                    Arc(to: f, line: line)
                        .stroke(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing), style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .opacity(guess ? 0.5 : 1)
                    ArcDot(at: f, line: line, size: line * 0.62).fill(.white)
                }
                if let pace, left != nil {
                    ArcMark(at: pace / 100, line: line).stroke(EmberTokens.Colors.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: f)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(number).font(.ember(width * 0.24)).monospacedDigit().tracking(-0.5).rollingNumber(number, amount: left)
                if left != nil { Text("%").font(.ember(width * 0.115)) }
            }
            .lineLimit(1).fixedSize()
            .padding(.bottom, width * 0.02)
        }
        .frame(width: width, height: width / 2 + line / 2)
    }
}
