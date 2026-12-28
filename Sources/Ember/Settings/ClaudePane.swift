import SwiftUI

struct ClaudePane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if store.liveClaude { statusCard }
        SettingsGroup(tr("Quota en direct", "Live quota"),
                      footer: tr("Ember demande le quota à Claude Code, qu'il lance brièvement en arrière-plan, sans envoyer de message à Claude. Claude Code utilise sa propre connexion : Ember n'a pas accès à tes identifiants. Il faut l'avoir installé et connecté avec un abonnement Claude. Désactivé, la session 5 h est estimée à partir de ta consommation.", "Ember asks Claude Code for the quota, running it briefly in the background, without sending any message to Claude. Claude Code uses its own sign-in: Ember has no access to your credentials. It must be installed and signed in with a Claude subscription. When off, the 5-hour session is estimated from your usage.")) {
            SettingsRow(symbol: "antenna.radiowaves.left.and.right", title: tr("Lire le quota réel du compte Claude", "Read the real Claude account quota")) {
                Toggle(tr("Lire le quota réel du compte Claude", "Read the real Claude account quota"), isOn: store.$liveClaude).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.liveClaude) { store.retryLive() }
            }
        }
        SettingsGroup(tr("Abonnement", "Subscription"), footer: tr("Ember compare ce prix avec ton usage de Claude du mois, calculé aux prix de l'API, pour dire si l'abonnement est rentable. Laisse 0 pour ne pas l'afficher. Le jour de renouvellement est sur ta page de facturation Claude.", "Ember compares this price with your Claude use this month, at API prices, to tell whether the subscription pays off. Leave 0 to hide it. The renewal day is on your Claude billing page.")) {
            SettingsRow(symbol: "creditcard", title: tr("Prix de l'abonnement Claude", "Claude subscription price"),
                        detail: store.subscriptionValue.map(\.sentence) ?? tr("Par mois (Pro : \(amount(20, digits: 0)), Max : \(amount(100, digits: 0)) ou \(amount(200, digits: 0))).", "Per month (Pro: \(amount(20, digits: 0)), Max: \(amount(100, digits: 0)) or \(amount(200, digits: 0))).")) {
                TextField(tr("Aucun", "None"), value: Currency.current.input(store.$subscriptionPrice), format: Currency.current.field)
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(tr("Prix de l'abonnement Claude", "Claude subscription price"))
            }
            SettingsRow(symbol: "arrow.triangle.2.circlepath", title: tr("Jour de renouvellement", "Renewal day"),
                        detail: store.renewalValue().map { r in tr("Prochain : \(Renewal.when(r.days)). Rentabilisé à \(Renewal.percent(r.value)) % pour l'instant.", "Next: \(Renewal.when(r.days)). \(Renewal.percent(r.value))% paid off so far.") }
                            ?? tr("Ember te prévient 3 jours avant, avec un bilan et un conseil.", "Ember tells you 3 days before, with a summary and advice.")) {
                Picker(tr("Jour de renouvellement", "Renewal day"), selection: store.$renewDay) {
                    Text(tr("Aucun", "None")).tag(0)
                    ForEach(1...31, id: \.self) { Text(tr("Le \($0)", "On the \($0)")).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
        }
    }

    private var statusCard: some View {
        let (color, symbol, title, detail): (Color, String, String, String) = switch store.liveProblem {
        case nil where store.liveStatus == "OK":
            (EmberTokens.Colors.success, "checkmark", tr("Connecté", "Connected"), tr("Le quota affiché est celui de ton compte, lu en direct.", "The quota shown is your account’s, read live."))
        case nil:
            (.gray, "hourglass", tr("En attente", "Waiting"), tr("Première lecture en cours…", "First reading in progress…"))
        case .notInstalled:
            (EmberTokens.Colors.warning, "arrow.down.circle", tr("Claude Code introuvable", "Claude Code not found"),
             tr("Ember lit le quota avec Claude Code, la version du Terminal. Installe-le, puis connecte-toi avec ton abonnement Claude.", "Ember reads the quota with Claude Code, the Terminal version. Install it, then sign in with your Claude subscription."))
        case .unavailable:
            (EmberTokens.Colors.danger, "xmark", tr("Pas de quota", "No quota"), store.liveStatus)
        case .failed:
            (EmberTokens.Colors.warning, "exclamationmark.triangle", tr("Lecture impossible", "Can’t read"),
             store.liveStatus + tr(" Ember réessaiera tout seul. Si cela dure, ouvre Claude Code pour vérifier ta connexion.", " Ember will try again on its own. If it lasts, open Claude Code to check your sign-in."))
        }
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(EmberTokens.Typography.cardTitle)
                Text(detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                if let problem = store.liveProblem {
                    HStack {
                        Button(problem.fixTitle) { problem.fix() }.emberProminent().tint(EmberTokens.Colors.accent)
                        Button(tr("Réessayer", "Try again")) { store.retryLive() }.disabled(store.liveRetrying)
                        if store.liveRetrying { ProgressView().controlSize(.small) }
                    }
                    .padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: EmberTokens.cornerRadius, style: .continuous).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: EmberTokens.cornerRadius, style: .continuous).strokeBorder(color.opacity(0.3)))
    }
}
