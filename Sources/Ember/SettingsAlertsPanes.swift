import AppKit
import SwiftUI

// MARK: - Notifications

struct AlertsPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags

    var forecastRange: String {
        let f = store.monthForecast
        return f.hasRange ? " (probablement entre \(money(f.low)) et \(money(f.high)))" : ""
    }

    var body: some View {
        let budget = store.monthlyBudget
        let spent = store.monthCost
        SettingsGroup("Budget mensuel", footer: "Notification à 80 % puis à 100 % du budget. Le dépassement prévu est signalé une fois par mois, à partir du 5. Laisse 0 pour désactiver ces alertes.") {
            SettingsRow(symbol: "dollarsign.circle", title: "Budget", detail: "En équivalent API (USD).") {
                TextField("Aucun", value: store.$monthlyBudget, format: .currency(code: "USD").precision(.fractionLength(0)))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Budget mensuel")
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Ce mois-ci").foregroundStyle(.secondary)
                    Spacer()
                    Text(money(spent)).font(.title3.weight(.semibold)).monospacedDigit()
                    if budget > 0 { Text("sur \(money(budget))").foregroundStyle(.secondary) }
                }
                if budget > 0 {
                    let f = min(spent / budget, 1)
                    ProgressView(value: f).tint(f >= 1 ? .red : f >= 0.8 ? .orange : .green)
                }
                Text("Projection en fin de mois : \(money(store.monthProjection))" + forecastRange).font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            SettingsRow(symbol: "chart.line.uptrend.xyaxis", title: "Prévenir si le budget risque d'être dépassé") {
                Toggle("Prévenir si le budget risque d'être dépassé", isOn: store.$budgetForecast).labelsHidden().toggleStyle(.switch)
            }
            .disabled(budget <= 0)
        }
        ProjectBudgetsGroup()
        SettingsGroup("Quotas d'abonnement", footer: "Chaque alerte est envoyée une seule fois par fenêtre (5 h, hebdomadaire…). L'épuisement prévu tient compte du rythme depuis le début de la fenêtre : une courte période intense peut le déclencher.") {
            SettingsRow(symbol: "exclamationmark.triangle", title: "Prévenir quand il reste") {
                Picker("Prévenir quand il reste", selection: store.$quotaAlert) {
                    Text("Jamais").tag(0)
                    ForEach([30, 20, 10, 5], id: \.self) { Text("\($0) %").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            SettingsRow(symbol: "xmark.octagon", title: "Prévenir quand la limite est atteinte") {
                Toggle("Prévenir quand la limite est atteinte", isOn: store.$quotaAlertFull).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "chart.line.downtrend.xyaxis", title: "Prévenir si le quota risque de s'épuiser",
                        detail: "Si, à ce rythme, il ne tient pas jusqu'à sa réinitialisation.") {
                Toggle("Prévenir si le quota risque de s'épuiser", isOn: store.$quotaAlertRunOut).labelsHidden().toggleStyle(.switch)
            }
            SettingsRow(symbol: "arrow.counterclockwise", title: "Prévenir quand le quota est de nouveau disponible",
                        detail: "Après avoir atteint sa limite.") {
                Toggle("Prévenir quand le quota est de nouveau disponible", isOn: store.$quotaAlertBack).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup("Bilan de la semaine", footer: "Envoyé le lundi à partir de 8 h, ou plus tard dans la semaine si ton Mac était éteint. Une semaine sans dépense n'a pas de bilan.") {
            SettingsRow(symbol: "calendar", title: "Recevoir le bilan de la semaine",
                        detail: "Dépense du lundi au dimanche, évolution et projet principal.") {
                Toggle("Recevoir le bilan de la semaine", isOn: store.$weekReport).labelsHidden().toggleStyle(.switch)
            }
        }
        SettingsGroup {
            SettingsRow(symbol: "bell", title: "Tester les notifications",
                        detail: flags.noticeTesting ? "Envoi…" : flags.noticeTested && store.noticeProblem == nil
                            ? "Notification envoyée. Si elle n'apparaît pas, regarde le mode Concentration et le style des alertes d'Ember."
                            : "Envoie une notification d'essai.") {
                Button("Envoyer") {
                    flags.noticeTesting = true
                    store.notify(Notice(title: "Ember", body: "Les notifications fonctionnent.", id: "test-" + UUID().uuidString)) { _ in
                        flags.noticeTesting = false
                        flags.noticeTested = true
                    }
                }
                .disabled(flags.noticeTesting)
            }
            if let problem = store.noticeProblem {
                HStack(spacing: 12) {
                    WarningText(problem)
                    Spacer()
                    Button("Ouvrir les réglages de macOS") { Notifier.openSystemSettings() }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
    }
}

// MARK: - Compte Claude

struct ClaudePane: View {
    @EnvironmentObject var store: Store

    var body: some View {
        if store.liveClaude { statusCard }
        SettingsGroup("Quota en direct",
                      footer: "Ember demande le quota à Claude Code, qu'il lance brièvement en arrière-plan, sans envoyer de message à Claude. Claude Code utilise sa propre connexion : Ember n'a pas accès à tes identifiants. Il faut l'avoir installé et connecté avec un abonnement Claude. Désactivé, la session 5 h est estimée à partir de ta consommation.") {
            SettingsRow(symbol: "antenna.radiowaves.left.and.right", title: "Lire le quota réel du compte Claude") {
                Toggle("Lire le quota réel du compte Claude", isOn: store.$liveClaude).labelsHidden().toggleStyle(.switch)
                    .onChange(of: store.liveClaude) { store.retryLive() }
            }
        }
    }

    private var statusCard: some View {
        let (color, symbol, title, detail): (Color, String, String, String) = switch store.liveProblem {
        case nil where store.liveStatus == "OK":
            (.green, "checkmark", "Connecté", "Le quota affiché est celui de ton compte, lu en direct.")
        case nil:
            (.gray, "hourglass", "En attente", "Première lecture en cours…")
        case .notInstalled:
            (.orange, "arrow.down.circle", "Claude Code introuvable",
             "Ember lit le quota avec Claude Code, la version du Terminal. Installe-le, puis connecte-toi avec ton abonnement Claude.")
        case .unavailable:
            (.red, "xmark", "Pas de quota", store.liveStatus)
        case .failed:
            (.orange, "exclamationmark.triangle", "Lecture impossible",
             store.liveStatus + " Ember réessaiera tout seul. Si cela dure, ouvre Claude Code pour vérifier ta connexion.")
        }
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let problem = store.liveProblem {
                    HStack {
                        Button(problem.fixTitle) { problem.fix() }.emberProminent().tint(.orange)
                        Button("Réessayer") { store.retryLive() }.disabled(store.liveRetrying)
                        if store.liveRetrying { ProgressView().controlSize(.small) }
                    }
                    .padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(color.opacity(0.3)))
    }
}

/// Connection state of the live Claude quota, as a coloured dot and a short word.
struct ClaudeLinkStatus: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let (c, t): (Color, String) = switch store.liveProblem {
        case nil: store.liveStatus == "OK" ? (.green, "Connecté") : (.gray, "En attente")
        case .notInstalled: (.orange, "Introuvable")
        case .unavailable: (.red, "Pas de quota")
        case .failed: (.orange, "Lecture impossible")
        }
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t)
        }
    }
}
