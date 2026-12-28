import SwiftUI

/// Quota missing: explain why and offer the opt-in.
struct QuotaMissing: View {
    @EnvironmentObject var store: Store
    let provider: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("Quota indisponible", "Quota unavailable"), systemImage: "gauge.with.dots.needle.0percent").font(EmberTokens.Typography.cardTitle)
            if provider == "claude" {
                Text(tr("Ember n'a pas de relevé récent du quota Claude. La lecture en direct passe par Claude Code, qui doit être installé et connecté avec un abonnement Claude. L'historique se construit ensuite tout seul.", "Ember has no recent reading of the Claude quota. Live reading goes through Claude Code, which must be installed and signed in with a Claude subscription. The history then builds up on its own."))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                HStack {
                    Button(store.liveClaude ? tr("Lecture activée — actualiser", "Reading on — refresh") : tr("Activer la lecture en direct", "Turn on live reading")) {
                        if store.liveClaude { store.retryLive() } else { store.liveClaude = true; store.refresh() }
                    }
                    .disabled(store.liveRetrying)
                    if !store.liveStatus.isEmpty { Text(store.liveStatus).font(.caption).foregroundStyle(EmberTokens.Colors.muted) }
                }
            } else {
                Text(tr("Aucun relevé de quota local récent pour cette source.", "No recent local quota reading for this source.")).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
        }
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading)
        .emberCard()
    }
}
