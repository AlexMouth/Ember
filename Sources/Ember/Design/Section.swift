import SwiftUI

/// The thin line between two rows. The system's own takes the colour of the text, too strong here.
struct Hairline: View {
    var body: some View { Rectangle().fill(EmberTokens.Colors.divider).frame(height: 1).accessibilityHidden(true) }
}

struct Section_: View {
    let title: String
    var trailing: String = ""
    /// The "?" next to the title; nil takes the one `CardHelp` has for this title.
    var help: String? = nil
    /// Name under which the folded state is remembered; nil for a card that never folds.
    var fold: String? = nil
    @ViewBuilder var content: () -> AnyView
    var body: some View {
        if let fold {
            CollapsibleSection(id: fold, title: title) { header } content: { content() }
        } else {
            header.emberSection { content() }
        }
    }

    private var header: some View {
        HStack {
            Text(title).font(EmberTokens.Typography.cardTitle).accessibilityAddTraits(.isHeader).withHelp(title, help)
            Spacer()
            if !trailing.isEmpty { Text(trailing).emberCaption() }
        }
    }
}

func shareBar(_ f: Double, _ c: Color) -> some View { LevelBar(value: f, colors: [c]) }

/// A rounded bar over its track. `mark` is a small upright line: the even pace, a budget.
struct LevelBar: View {
    let value: Double
    var colors: [Color] = [EmberTokens.Colors.accent]
    var mark: Double? = nil
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(EmberTokens.Colors.track)
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: value > 0 ? max(height, g.size.width * min(value, 1)) : 0)
                if let mark {
                    Capsule().fill(EmberTokens.Colors.ink).frame(width: 2, height: height + 7)
                        .offset(x: g.size.width * min(max(mark, 0), 1) - 1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: mark == nil ? height : height + 7)
        .accessibilityHidden(true)
    }
}

/// One bar cut in several colours; `whole` is what the full width stands for.
struct StackedBar: View {
    let parts: [(color: Color, value: Double)]
    let whole: Double
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { g in
            let used = parts.filter { $0.value > 0 }
            HStack(spacing: 0) {
                ForEach(used.indices, id: \.self) { i in
                    Rectangle().fill(used[i].color).frame(width: g.size.width * used[i].value / max(whole, 0.0001))
                }
            }
            .clipShape(Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(EmberTokens.Colors.track, in: Capsule())
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
