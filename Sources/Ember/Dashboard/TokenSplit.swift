import SwiftUI

/// Tokens of some records by kind, for the hover bubble of a « Tokens » figure.
struct TokenSplit: Equatable {
    var input = 0, output = 0, cacheRead = 0, cacheWrite = 0
    var total: Int { input + output + cacheRead + cacheWrite }

    static func of(_ rs: [UsageRecord]) -> TokenSplit {
        rs.reduce(into: TokenSplit()) {
            $0.input += $1.input; $0.output += $1.output
            $0.cacheRead += $1.cacheRead; $0.cacheWrite += $1.cacheWrite
        }
    }

    /// Kind, count and colour, in reading order.
    var parts: [(name: String, value: Int, color: Color)] {
        [(tr("Entrée", "Input"), input, Palette.codex.color), (tr("Sortie", "Output"), output, EmberTokens.Colors.accent),
         (tr("Cache lu", "Cache read"), cacheRead, Palette.gemini.color), (tr("Cache écrit", "Cache write"), cacheWrite, Palette.gaugeStart.color)]
    }
}

/// The exact count in big, its split as one bar, then one row per kind with its share.
struct TokenSplitView: View {
    let split: TokenSplit

    private func exact(_ n: Int) -> String { n.formatted(.number.locale(Lang.locale)) }
    private func share(_ n: Int) -> String {
        guard split.total > 0 else { return "—" }
        let r = Double(n) / Double(split.total)
        if n > 0, r < 0.001 { return "< 0,1 %".replacingOccurrences(of: ",", with: Lang.locale.decimalSeparator ?? ",") }
        return r.formatted(.percent.precision(.fractionLength(r < 0.1 ? 1 : 0)).locale(Lang.locale))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Tokens · nombre exact", "Tokens · exact count").uppercased())
                    .font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(EmberTokens.Colors.muted)
                Text(exact(split.total)).font(.ember(26))
                    .monospacedDigit().tracking(-0.5).lineLimit(1)
            }
            bar
            VStack(spacing: 8) {
                ForEach(split.parts, id: \.name) { p in
                    HStack(spacing: 8) {
                        Circle().fill(p.color).frame(width: 8, height: 8)
                        Text(p.name).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                        Spacer(minLength: 16)
                        Text(exact(p.value)).font(.callout.weight(.semibold)).monospacedDigit()
                        Text(share(p.value)).font(.caption).foregroundStyle(EmberTokens.Colors.faint).monospacedDigit()
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
        .frame(width: 290)
        .emberSheet()
    }

    /// One capsule cut in four, 2 pt apart; a kind that is used keeps at least a sliver.
    private var bar: some View {
        GeometryReader { geo in
            let used = split.parts.filter { $0.value > 0 }
            let room = max(0, geo.size.width - CGFloat(max(0, used.count - 1)) * 2)
            HStack(spacing: 2) {
                ForEach(used, id: \.name) { p in
                    Capsule().fill(p.color.gradient)
                        .frame(width: max(4, room * CGFloat(p.value) / CGFloat(max(1, split.total))))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
