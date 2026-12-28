import SwiftUI

/// The cards of the home page that can be moved or hidden.
enum HomeCard: String, CaseIterable, Identifiable {
    case lookout, limits, value, small, money, analyses
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lookout: tr("À regarder", "Worth a look")
        case .limits: tr("Limites des abonnements", "Subscription limits")
        case .value: tr("Rentabilité de l'abonnement", "Subscription value")
        case .small: tr("Objectif, budgets et badges", "Goal, budgets and badges")
        case .money: tr("Où part l'argent", "Where the money goes")
        case .analyses: tr("Lien vers les analyses", "Link to the analyses")
        }
    }
}

/// Order of the home cards and the ones hidden, kept in one line: "limits,-lookout,small,…" ("-" = hidden).
struct HomeLayout: Equatable {
    var order: [HomeCard]
    var hidden: Set<HomeCard>

    static let standard = HomeLayout(order: [.limits, .money, .lookout, .small, .value, .analyses], hidden: [])

    init(order: [HomeCard], hidden: Set<HomeCard>) { self.order = order; self.hidden = hidden }

    /// Unknown names are dropped; cards missing from the line come back at their usual place.
    init(_ text: String) {
        var order: [HomeCard] = [], hidden: Set<HomeCard> = []
        for part in text.split(separator: ",") {
            let off = part.hasPrefix("-")
            guard let card = HomeCard(rawValue: String(off ? part.dropFirst() : part)), !order.contains(card) else { continue }
            order.append(card)
            if off { hidden.insert(card) }
        }
        for (i, card) in Self.standard.order.enumerated() where !order.contains(card) {
            order.insert(card, at: min(i, order.count))
        }
        self.init(order: order, hidden: hidden)
    }

    var text: String { order.map { (hidden.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",") }
    var visible: [HomeCard] { order.filter { !hidden.contains($0) } }

    /// Moves a card one place up (-1) or down (+1) among the visible ones.
    mutating func move(_ card: HomeCard, by step: Int) {
        let shown = visible
        guard let i = shown.firstIndex(of: card), shown.indices.contains(i + step) else { return }
        let other = shown[i + step]
        guard let a = order.firstIndex(of: card), let b = order.firstIndex(of: other) else { return }
        order.swapAt(a, b)
    }

    func canMove(_ card: HomeCard, by step: Int) -> Bool {
        guard let i = visible.firstIndex(of: card) else { return false }
        return visible.indices.contains(i + step)
    }
}

extension View {
    /// Right-click on a home card: move it up or down, or hide it.
    func homeCardMenu(_ card: HomeCard, _ layout: Binding<String>) -> some View {
        contextMenu {
            let current = HomeLayout(layout.wrappedValue)
            Button(tr("Monter", "Move up"), systemImage: "arrow.up") {
                var l = current; l.move(card, by: -1); layout.wrappedValue = l.text
            }.disabled(!current.canMove(card, by: -1))
            Button(tr("Descendre", "Move down"), systemImage: "arrow.down") {
                var l = current; l.move(card, by: 1); layout.wrappedValue = l.text
            }.disabled(!current.canMove(card, by: 1))
            Hairline()
            Button(tr("Masquer cette carte", "Hide this card"), systemImage: "eye.slash") {
                var l = current; l.hidden.insert(card); layout.wrappedValue = l.text
            }
        }
    }
}

/// At the bottom of the home page, while cards are hidden: one click shows them again.
struct HiddenCardsBar: View {
    let hidden: [HomeCard]
    let showAll: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.slash").foregroundStyle(EmberTokens.Colors.muted)
            Text(hidden.count == 1 ? tr("1 carte masquée : ", "1 hidden card: ") : tr("\(hidden.count) cartes masquées : ", "\(hidden.count) hidden cards: "))
                .foregroundStyle(EmberTokens.Colors.muted)
                + Text(hidden.map(\.title).joined(separator: ", ")).foregroundStyle(EmberTokens.Colors.muted)
            Spacer()
            Button(tr("Tout réafficher", "Show all"), action: showAll).emberSoft()
        }
        .font(.callout).padding(14).emberCard(radius: EmberTokens.cornerRadius)
    }
}
