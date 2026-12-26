import SwiftUI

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
            Text(title).font(.headline).accessibilityAddTraits(.isHeader).withHelp(title, help)
            Spacer()
            if !trailing.isEmpty { Text(trailing).emberCaption() }
        }
    }
}

func shareBar(_ f: Double, _ c: Color) -> some View {
    GeometryReader { g in
        ZStack(alignment: .leading) {
            Capsule().fill(Color.secondary.opacity(0.15))
            Capsule().fill(c).frame(width: max(3, g.size.width * min(max(f, 0), 1)))
        }
    }.frame(height: 5)
}
