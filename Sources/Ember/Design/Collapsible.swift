import SwiftUI

/// Dashboard sections the user folded, kept in the preferences as "sessions,models".
enum CollapsedSections {
    static let key = "collapsedSections"

    static func ids(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    static func contains(_ id: String, in raw: String) -> Bool { ids(raw).contains(id) }

    /// Sorted, so the same choice is always written the same way.
    static func toggled(_ id: String, in raw: String) -> String {
        ids(raw).symmetricDifference([id]).sorted().joined(separator: ",")
    }
}

/// A card whose header folds and unfolds its content; the choice survives a restart.
struct CollapsibleSection<Header: View, Content: View>: View {
    let id: String
    /// Spoken with the button, which shows only an arrow.
    let title: String
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content
    @AppStorage(CollapsedSections.key) private var raw = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let folded = CollapsedSections.contains(id, in: raw)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                header()
                Button(action: toggle) {
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.muted)
                        .rotationEffect(.degrees(folded ? -90 : 0))
                        .frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(folded ? tr("Déplier", "Expand") : tr("Replier", "Collapse"))
                .accessibilityLabel(folded ? tr("Déplier \(title)", "Expand \(title)") : tr("Replier \(title)", "Collapse \(title)"))
                .accessibilityValue(folded ? tr("repliée", "collapsed") : tr("dépliée", "expanded"))
            }
            // The whole line folds the card, not only the small arrow.
            .contentShape(Rectangle())
            .onTapGesture(perform: toggle)
            if !folded {
                content().padding(.top, 14).transition(.opacity)
            }
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // While the height moves, nothing sticks out of the card.
        .clipShape(RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous))
        .emberCard()
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .snappy) { raw = CollapsedSections.toggled(id, in: raw) }
    }
}
