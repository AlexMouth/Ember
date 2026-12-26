import Foundation

/// The order of the sessions. Equal ones go from the most recent to the oldest.
enum SessionSort: String, CaseIterable, Identifiable {
    case recent = "Plus récentes", cost = "Plus chères", active = "Plus longues", tokens = "Plus de tokens"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recent: tr("Plus récentes", "Most recent"); case .cost: tr("Plus chères", "Most expensive")
        case .active: tr("Plus longues", "Longest"); case .tokens: tr("Plus de tokens", "Most tokens")
        }
    }
    /// Kept in the preferences instead of the text shown on screen, which can change.
    var key: String {
        switch self { case .recent: "recent"; case .cost: "cost"; case .active: "active"; case .tokens: "tokens" }
    }

    private func value(_ s: SessionInfo) -> Double {
        switch self { case .recent: 0; case .cost: s.cost; case .active: s.active; case .tokens: Double(s.tokens) }
    }

    func sorted(_ list: [SessionInfo]) -> [SessionInfo] {
        list.sorted { (value($0), $0.last, $0.id) > (value($1), $1.last, $1.id) }
    }
}
