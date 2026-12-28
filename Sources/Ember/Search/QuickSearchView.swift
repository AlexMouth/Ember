import SwiftUI

/// The search shown over the window.
final class QuickSearchState: ObservableObject {
    @Published private(set) var shown = false
    @Published var query = "" { didSet { if query != oldValue { find() } } }
    @Published private(set) var results: [QuickItem] = []
    @Published private(set) var index = 0
    /// Read once at opening: a list that moves while one types is hard to aim at.
    private var items: [QuickItem] = []

    var selected: QuickItem? { results.indices.contains(index) ? results[index] : nil }

    func open(_ items: [QuickItem]) {
        self.items = items
        query = ""
        find()
        shown = true
    }

    func close() {
        shown = false
        query = ""
        items = []
        results = []
    }

    func move(_ step: Int) {
        guard !results.isEmpty else { return }
        index = (index + step + results.count) % results.count
    }

    private func find() {
        results = QuickSearch.find(query, in: items)
        index = 0
    }

    enum Key: Equatable { case up, down, open, close }

    /// What a key does while the search is shown, nil when it only types.
    static func key(_ code: UInt16) -> Key? {
        switch code {
        case 126: .up
        case 125: .down
        case 36, 76: .open
        case 53: .close
        default: nil
        }
    }
}

/// Apart from the window, which is not drawn again for each letter typed.
struct QuickSearchOverlay: View {
    @ObservedObject var state: QuickSearchState
    var body: some View {
        if state.shown { QuickSearchView(state: state) { AppDelegate.current?.open($0) } }
    }
}

struct QuickSearchView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var state: QuickSearchState
    let open: (QuickItem) -> Void
    @FocusState private var typing: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(.ultraThinMaterial).overlay(Palette.shadow.color).ignoresSafeArea()
                .contentShape(Rectangle()).onTapGesture { state.close() }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(EmberTokens.Colors.muted).accessibilityHidden(true)
                    TextField(tr("Conversation, projet, page ou réglage", "Conversation, project, page or setting"), text: $state.query)
                        .textFieldStyle(.plain).font(.title3).focused($typing)
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                Rectangle().fill(EmberTokens.Colors.divider).frame(height: 1)
                if state.results.isEmpty {
                    Text(tr("Rien trouvé.", "Nothing found.")).foregroundStyle(EmberTokens.Colors.muted).padding(24)
                } else {
                    list
                }
            }
            .frame(width: 560)
            .background(EmberTokens.Colors.panel, in: RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: EmberTokens.cardRadius, style: .continuous).strokeBorder(Palette.cardLine.color))
            .shadow(color: Palette.shadow.color, radius: 28, y: 14)
            .padding(.top, 60)
        }
        .onAppear { typing = true }
        .onChange(of: store.discreet) { _, _ in state.close() }  // the list may hold titles that just became hidden
        .accessibilityAddTraits(.isModal)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(state.results.enumerated()), id: \.element.id) { i, item in
                        if i == 0 || state.results[i - 1].kind != item.kind {
                            Text(item.kind.title).font(.caption.weight(.semibold)).foregroundStyle(EmberTokens.Colors.muted)
                                .padding(.horizontal, 10).padding(.top, i == 0 ? 2 : 10).padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                        }
                        row(item, on: i == state.index).id(item.id)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 400)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: state.index) { _, _ in if let id = state.selected?.id { proxy.scrollTo(id) } }
        }
    }

    private func row(_ item: QuickItem, on: Bool) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 10) {
                Group {
                    if let p = item.provider { ProviderIcon(id: p, size: 15) } else { Image(systemName: item.symbol).foregroundStyle(EmberTokens.Colors.muted) }
                }
                .frame(width: 22).accessibilityHidden(true)
                Text(item.title).lineLimit(1)
                Spacer(minLength: 8)
                Text(item.detail).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 200, alignment: .trailing)
                if let d = item.date {
                    Text(d.formatted(Date.FormatStyle(locale: Lang.locale).day().month())).font(.caption.monospacedDigit()).foregroundStyle(EmberTokens.Colors.faint).fixedSize()
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(on ? EmberTokens.Colors.accent.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: EmberTokens.controlRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
