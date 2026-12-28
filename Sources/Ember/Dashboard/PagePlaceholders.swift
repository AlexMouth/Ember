import SwiftUI

/// Shown until the first reading ends: before that, nobody knows what an agent has to show.
struct ReadingPage: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(tr("Lecture des journaux en cours…", "Reading logs…")).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
        }
        .accessibilityElement(children: .combine)
        .padding(EmberTokens.cardPadding).frame(maxWidth: .infinity, alignment: .leading).emberCard()
    }
}

struct DetectedPage: View {
    let p: ProviderInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ProviderIcon(id: p.id, symbol: p.symbol, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.ember(24))
                    HStack(spacing: 6) {
                        Circle().fill(isRunning(p) ? EmberTokens.Colors.success : EmberTokens.Colors.quiet).frame(width: 7, height: 7)
                        Text(isRunning(p) ? tr("En cours d'utilisation", "In use") : tr("Installé", "Installed")).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(EmberTokens.cardPadding).emberCard()
            Section_(title: tr("Suivi", "Tracking")) {
                AnyView(VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Ember voit cette IA sur ton Mac, mais elle ne laisse aucun compteur de tokens ni de quota lisible en local (l'usage est géré côté serveur). Aucune dépense ne peut donc être calculée.", "Ember sees this AI on your Mac, but it leaves no token or quota counter readable locally (usage is tracked on the server). So no spend can be calculated."))
                        .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                    Text(tr("Lit : ", "Reads: ") + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(EmberTokens.Colors.faint)
                })
            }
        }
    }
}
