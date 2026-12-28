import AppKit
import SwiftUI

struct AboutPane: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88)
            Text("Ember").font(EmberTokens.Typography.verdict)
            Text(tr("Suivi local de la consommation de tes IA de développement", "Local tracking of your coding AIs’ usage")).foregroundStyle(EmberTokens.Colors.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        SettingsGroup(tr("Mises à jour", "Updates"), footer: tr("Chaque mise à jour est vérifiée (signature Ed25519) avant d'être installée ; en cas d'échec, l'ancienne version est restaurée.", "Each update is checked (Ed25519 signature) before it is installed; if it fails, the previous version is restored.")) {
            UpdateRow().padding(.horizontal, 14).padding(.vertical, 12)
        }
        SettingsGroup(tr("Confidentialité", "Privacy")) {
            SettingsRow(symbol: "lock.shield", tint: EmberTokens.Colors.accent, title: tr("Calculé sur ton Mac", "Computed on your Mac"),
                        detail: tr("Ember ne contacte que GitHub, pour ses mises à jour, et models.dev, pour les prix, sans envoyer tes données d'usage. Pour lire le quota Claude, il lance Claude Code, qui communique avec Anthropic.", "Ember only contacts GitHub, for its updates, and models.dev, for prices, without sending your usage data. To read the Claude quota, it runs Claude Code, which talks to Anthropic."))
            SettingsRow(symbol: "hand.wave", tint: EmberTokens.Colors.accent, title: tr("Présentation d'Ember", "Ember tour"),
                        detail: tr("Les écrans du premier lancement : tes IA, la barre des menus, les alertes, la flamme.", "The first-launch screens: your AIs, the menu bar, the alerts, the flame.")) {
                Button(tr("Revoir", "Show again")) { AppDelegate.current?.showWelcome() }
            }
            SettingsRow(symbol: "chevron.left.forwardslash.chevron.right", title: tr("Code source", "Source code")) {
                Link("GitHub", destination: URL(string: "https://github.com/AlexMouth/Ember")!)
            }
            SettingsRow(symbol: "dollarsign.circle", title: tr("Prix des modèles", "Model prices")) {
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
        }
    }
}
