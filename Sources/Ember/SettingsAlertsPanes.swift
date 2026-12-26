import AppKit
import SwiftUI

// MARK: - Notifications

struct AlertsPane: View {
    @EnvironmentObject var store: Store
    @ObservedObject var flags: SettingsFlags

    var forecastRange: String {
        let f = store.monthForecast
        return f.hasRange ? tr(" (probablement entre \(money(f.low)) et \(money(f.high)))", " (probably between \(money(f.low)) and \(money(f.high)))") : ""
    }

    var body: some View {
        let budget = store.monthlyBudget
        let spent = store.monthCost
        SettingsGroup(tr("Pause", "Pause"), footer: tr("Pendant la pause, les alertes ne sont pas envoyées, ni après. Les bilans de la semaine et du mois attendent la fin de la pause.", "During the pause, alerts are not sent, not even afterwards. The weekly and monthly summaries wait for the pause to end.")) {
            SettingsRow(symbol: store.pausedUntil() == nil ? "bell" : "bell.slash", title: tr("Mettre les alertes en pause", "Pause the alerts"),
                        detail: store.pausedUntil() == nil ? tr("Pour une réunion ou une session de travail intense.", "For a meeting or an intense work session.") : store.pauseText) {
                HStack {
                    if store.pausedUntil() != nil { Button(tr("Reprendre", "Resume")) { store.pauseAlerts(nil) } }
                    PauseMenu()
                }
            }
        }
        SettingsGroup {
            SettingsRow(symbol: "bell", title: tr("Tester les notifications", "Test notifications"),
                        detail: flags.noticeTesting ? tr("Envoi…", "Sending…") : flags.noticeTested && store.noticeProblem == nil
                            ? tr("Notification envoyée. Si elle n'apparaît pas, regarde le mode Concentration et le style des alertes d'Ember.", "Notification sent. If it doesn’t show up, check Focus mode and Ember’s alert style.")
                            : tr("Envoie une notification d'essai.", "Sends a test notification.")) {
                Button(tr("Envoyer", "Send")) {
                    flags.noticeTesting = true
                    store.notify(Notice(title: "Ember", body: tr("Les notifications fonctionnent.", "Notifications work."), id: "test-" + UUID().uuidString)) { _ in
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
                    Button(tr("Ouvrir les réglages de macOS", "Open macOS Settings")) { Notifier.openSystemSettings() }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            if store.alertLogUnsaved {
                WarningText(SaveProblem.alertLog).padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            FoldSection(section: .quotas, flags: flags) {
                SettingsGroup(footer: tr("Chaque alerte est envoyée une seule fois par fenêtre (5 h, hebdomadaire…). L'épuisement prévu tient compte du rythme depuis le début de la fenêtre : une courte période intense peut le déclencher.", "Each alert is sent only once per window (5h, weekly…). The forecast run-out uses the pace since the window began: a short intense burst can trigger it.")) {
                    SettingsRow(symbol: "exclamationmark.triangle", title: tr("Prévenir quand il reste", "Warn when remaining")) {
                        Picker(tr("Prévenir quand il reste", "Warn when remaining"), selection: store.$quotaAlert) {
                            Text(tr("Jamais", "Never")).tag(0)
                            ForEach([30, 20, 10, 5], id: \.self) { Text("\($0)\(Lang.percent)").tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    SettingsRow(symbol: "xmark.octagon", title: tr("Prévenir quand la limite est atteinte", "Warn when the limit is reached")) {
                        Toggle(tr("Prévenir quand la limite est atteinte", "Warn when the limit is reached"), isOn: store.$quotaAlertFull).labelsHidden().toggleStyle(.switch)
                    }
                    SettingsRow(symbol: "chart.line.downtrend.xyaxis", title: tr("Prévenir si le quota risque de s'épuiser", "Warn if the quota may run out"),
                                detail: tr("Si, à ce rythme, il ne tient pas jusqu'à sa réinitialisation.", "If, at this pace, it won’t last until it resets.")) {
                        Toggle(tr("Prévenir si le quota risque de s'épuiser", "Warn if the quota may run out"), isOn: store.$quotaAlertRunOut).labelsHidden().toggleStyle(.switch)
                    }
                    SettingsRow(symbol: "arrow.counterclockwise", title: tr("Prévenir quand le quota est de nouveau disponible", "Warn when the quota is available again"),
                                detail: tr("Après avoir atteint sa limite.", "After it hit its limit.")) {
                        Toggle(tr("Prévenir quand le quota est de nouveau disponible", "Warn when the quota is available again"), isOn: store.$quotaAlertBack).labelsHidden().toggleStyle(.switch)
                    }
                }
            }
            FoldSection(section: .budgets, flags: flags) {
                SettingsGroup(tr("Budget mensuel", "Monthly budget"), footer: tr("Notification à 80 % puis à 100 % du budget. Le dépassement prévu est signalé une fois par mois, à partir du 5. Laisse 0 pour désactiver ces alertes.", "Notification at 80% then at 100% of the budget. A forecast overrun is flagged once a month, from the 5th. Leave 0 to turn these alerts off.")) {
                    SettingsRow(symbol: "dollarsign.circle", title: "Budget", detail: tr("En équivalent API.", "As API-equivalent cost.")) {
                        TextField(tr("Aucun", "None"), value: Currency.current.input(store.$monthlyBudget), format: Currency.current.field)
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(tr("Budget mensuel", "Monthly budget"))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(tr("Ce mois-ci", "This month")).foregroundStyle(.secondary)
                            Spacer()
                            Text(money(spent)).font(.title3.weight(.semibold)).monospacedDigit()
                            if budget > 0 { Text(tr("sur \(money(budget))", "of \(money(budget))")).foregroundStyle(.secondary) }
                        }
                        if budget > 0 {
                            let f = min(spent / budget, 1)
                            ProgressView(value: f).tint(f >= 1 ? EmberTokens.Colors.danger : f >= 0.8 ? EmberTokens.Colors.warning : EmberTokens.Colors.success)
                        }
                        Text(tr("Projection en fin de mois : \(money(store.monthProjection))", "Month-end projection: \(money(store.monthProjection))") + forecastRange).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    SettingsRow(symbol: "chart.line.uptrend.xyaxis", title: tr("Prévenir si le budget risque d'être dépassé", "Warn if the budget may be exceeded")) {
                        Toggle(tr("Prévenir si le budget risque d'être dépassé", "Warn if the budget may be exceeded"), isOn: store.$budgetForecast).labelsHidden().toggleStyle(.switch)
                    }
                    .disabled(budget <= 0)
                }
                MonthGoalGroup()
                ProjectBudgetsGroup()
                ProviderBudgetsGroup()
            }
            FoldSection(section: .unusual, flags: flags) {
                SettingsGroup(tr("Journée inhabituelle", "Unusual day"), footer: tr("Quand une journée coûte au moins 3 fois une journée habituelle, et plus de 10 $. Une fois par jour au plus, après 7 jours d'usage.", "When a day costs at least 3 times a usual day, and over $10. Once a day at most, after 7 days of use.")) {
                    SettingsRow(symbol: "exclamationmark.triangle", title: tr("Prévenir d'une dépense inhabituelle", "Warn about unusual spend"),
                                detail: tr("Repère une IA qui tourne en boucle.", "Spots an AI stuck in a loop.")) {
                        Toggle(tr("Prévenir d'une dépense inhabituelle", "Warn about unusual spend"), isOn: store.$unusualAlert).labelsHidden().toggleStyle(.switch)
                    }
                }
                SettingsGroup(tr("Conversation coûteuse", "Costly conversation"), footer: tr("Quand une seule conversation dépasse ce montant en une heure, en équivalent API. Une fois par conversation. Prévient plus tôt qu'une journée inhabituelle.", "When a single conversation goes over this amount in one hour, as API-equivalent cost. Once per conversation. Warns sooner than an unusual day.")) {
                    SettingsRow(symbol: "flame", title: tr("Prévenir au-delà de", "Warn above"),
                                detail: tr("Repère une conversation qui s'emballe.", "Spots a conversation running away.")) {
                        Picker(tr("Prévenir au-delà de", "Warn above"), selection: store.$sessionAlert) {
                            Text(tr("Jamais", "Never")).tag(0)
                            ForEach(SessionAlert.limits, id: \.self) { Text(amount(Double($0), digits: 0) + tr(" en 1 h", " in 1 h")).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .advancedOnly()
                SettingsGroup(tr("Conversation très longue", "Very long conversation"), footer: tr("Plus une conversation est longue, plus chaque message coûte cher : l'IA relit tout à chaque fois. Ember prévient une fois par conversation, et le rappelle dans la carte de la session en cours.", "The longer a conversation, the more each message costs: the AI rereads all of it every time. Ember warns once per conversation, and reminds you on the current session card.")) {
                    SettingsRow(symbol: "text.line.last.and.arrowtriangle.forward", title: tr("Prévenir au-delà de", "Warn above"),
                                detail: tr("Conseille de repartir sur une conversation neuve.", "Suggests starting a fresh conversation.")) {
                        Picker(tr("Prévenir au-delà de", "Warn above"), selection: store.$longAlert) {
                            Text(tr("Jamais", "Never")).tag(0)
                            ForEach(LongConversation.limits, id: \.self) { Text(tr("\($0) k tokens", "\($0)k tokens")).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .advancedOnly()
                SettingsGroup(tr("Cache expiré", "Expired cache"), footer: tr("Claude garde une conversation en mémoire 5 minutes (parfois 1 heure). Après une pause plus longue, le message suivant lui fait tout relire, bien plus cher. Seulement pour les longues conversations de Claude, une fois par pause.", "Claude keeps a conversation in memory for 5 minutes (sometimes 1 hour). After a longer pause, the next message makes it reread everything, at a much higher price. Only for long Claude conversations, once per pause.")) {
                    SettingsRow(symbol: "clock.badge.exclamationmark", title: tr("Prévenir quand le cache expire", "Warn when the cache expires"),
                                detail: tr("Dit combien coûtera le prochain message.", "Tells what the next message will cost.")) {
                        Toggle(tr("Prévenir quand le cache expire", "Warn when the cache expires"), isOn: store.$cacheAlert).labelsHidden().toggleStyle(.switch)
                    }
                }
                .advancedOnly()
                SettingsGroup(tr("Plusieurs IA en même temps", "Several AIs at once"), footer: tr("Ember additionne ce que coûtent toutes les conversations en cours, par minute. Une alerte toutes les 2 heures au plus.", "Ember adds up what all current conversations cost, per minute. One alert every 2 hours at most.")) {
                    SettingsRow(symbol: "square.stack.3d.up", title: tr("Prévenir à partir de", "Warn from"),
                                detail: tr("Conversations en cours au même moment.", "Conversations running at the same time.")) {
                        Picker(tr("Prévenir à partir de", "Warn from"), selection: store.$parallelAlert) {
                            Text(tr("Jamais", "Never")).tag(0)
                            ForEach(ParallelRun.counts, id: \.self) { Text(tr("\($0) conversations", "\($0) conversations")).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                .advancedOnly()
            }
            FoldSection(section: .reports, flags: flags) {
                EveningReportGroup()
                SettingsGroup(tr("Bilan de la semaine", "Weekly summary"), footer: tr("Envoyé le lundi à partir de 8 h, ou plus tard dans la semaine si ton Mac était éteint. Une semaine sans dépense n'a pas de bilan.", "Sent on Monday from 8 AM, or later in the week if your Mac was off. A week with no spend has no summary.")) {
                    SettingsRow(symbol: "calendar", title: tr("Recevoir le bilan de la semaine", "Get the weekly summary"),
                                detail: tr("Dépense du lundi au dimanche, évolution et projet principal.", "Spend from Monday to Sunday, trend and top project.")) {
                        Toggle(tr("Recevoir le bilan de la semaine", "Get the weekly summary"), isOn: store.$weekReport).labelsHidden().toggleStyle(.switch)
                    }
                }
                SettingsGroup(tr("Bilan du mois", "Monthly summary"), footer: tr("Envoyé le 1er du mois à partir de 8 h, ou plus tard si ton Mac était éteint. Un mois sans dépense n'a pas de bilan.", "Sent on the 1st from 8 AM, or later if your Mac was off. A month with no spend has no summary.")) {
                    SettingsRow(symbol: "calendar.badge.clock", title: tr("Recevoir le bilan du mois", "Get the monthly summary"),
                                detail: tr("Total, évolution, IA et projet principaux, jour le plus chargé.", "Total, trend, top AI and project, busiest day.")) {
                        Toggle(tr("Recevoir le bilan du mois", "Get the monthly summary"), isOn: store.$monthReport).labelsHidden().toggleStyle(.switch)
                    }
                }
            }
            FoldSection(section: .log, flags: flags) {
                AlertLogList(flags: flags)
            }
        }
    }
}

// MARK: - Foldable sections

/// The sections of the notifications page that fold, in their order.
enum AlertSection: String, CaseIterable {
    case quotas, budgets, unusual, reports, log

    var title: String {
        switch self {
        case .quotas: tr("Quotas d'abonnement", "Subscription quotas")
        case .budgets: tr("Budgets et objectif", "Budgets and goal")
        case .unusual: tr("Dépenses et conversations inhabituelles", "Unusual spend and conversations")
        case .reports: tr("Bilans", "Summaries")
        case .log: tr("Journal des alertes", "Alert log")
        }
    }

    var symbol: String {
        switch self {
        case .quotas: "gauge.with.dots.needle.67percent"
        case .budgets: "dollarsign.circle"
        case .unusual: "exclamationmark.triangle"
        case .reports: "calendar"
        case .log: "tray.full"
        }
    }

    private static let key = "alertSectionsOpen"

    static func load(_ d: UserDefaults = .standard) -> Set<AlertSection> {
        Set((d.stringArray(forKey: key) ?? []).compactMap(AlertSection.init))
    }

    static func save(_ open: Set<AlertSection>, _ d: UserDefaults = .standard) {
        d.set(open.map(\.rawValue).sorted(), forKey: key)
    }

    /// "a, b, c" with a capital, or `none` when the list is empty.
    static func line(_ parts: [String?], none: String) -> String {
        let kept = parts.compactMap { $0 }
        return kept.isEmpty ? none : kept.joined(separator: ", ").capitalizedFirst
    }
}

extension Store {
    /// What a folded section holds, in one line.
    func summary(of section: AlertSection) -> String {
        let off = tr("Aucune alerte active", "No alert on")
        switch section {
        case .quotas:
            return AlertSection.line([
                quotaAlert > 0 ? tr("sous \(quotaAlert)\(Lang.percent)", "below \(quotaAlert)\(Lang.percent)") : nil,
                quotaAlertFull ? tr("limite atteinte", "limit reached") : nil,
                quotaAlertRunOut ? tr("épuisement prévu", "forecast run-out") : nil,
                quotaAlertBack ? tr("de nouveau disponible", "available again") : nil], none: off)
        case .budgets:
            let projects = projectBudgets.values.filter { $0 > 0 }.count, ais = providerBudgets.values.filter { $0 > 0 }.count
            return AlertSection.line([
                monthlyBudget > 0 ? tr("\(money(monthlyBudget)) par mois", "\(money(monthlyBudget)) a month") : nil,
                monthGoal > 0 ? tr("objectif −\(monthGoal)\(Lang.percent)", "goal −\(monthGoal)\(Lang.percent)") : nil,
                projects > 0 ? tr("\(projects) projet\(projects > 1 ? "s" : "")", "\(projects) project\(projects > 1 ? "s" : "")") : nil,
                ais > 0 ? tr("\(ais) IA", "\(ais) AI\(ais > 1 ? "s" : "")") : nil], none: tr("Aucun budget", "No budget"))
        case .unusual:
            return AlertSection.line([
                unusualAlert ? tr("journée inhabituelle", "unusual day") : nil,
                sessionAlert > 0 ? tr("conversation coûteuse", "costly conversation") : nil,
                longAlert > 0 ? tr("conversation très longue", "very long conversation") : nil,
                cacheAlert ? tr("cache expiré", "expired cache") : nil,
                parallelAlert > 0 ? tr("plusieurs IA", "several AIs") : nil], none: off)
        case .reports:
            return AlertSection.line([
                eveningReport ? tr("chaque soir", "every evening") : nil,
                weekReport ? tr("chaque semaine", "every week") : nil,
                monthReport ? tr("chaque mois", "every month") : nil], none: tr("Aucun bilan", "No summary"))
        case .log:
            guard let last = alertLog.first else { return tr("Aucune alerte pour l'instant", "No alert yet") }
            let n = alertLog.count, day = shortDay(last.at)
            return n == 1 ? tr("1 alerte, le \(day)", "1 alert, on \(day)") : tr("\(n) alertes, la dernière le \(day)", "\(n) alerts, the last on \(day)")
        }
    }
}

/// A title with a one-line summary; a click shows or hides its settings.
struct FoldSection<Content: View>: View {
    @EnvironmentObject var store: Store
    let section: AlertSection
    @ObservedObject var flags: SettingsFlags
    @ViewBuilder var content: Content

    var body: some View {
        let open = flags.openAlerts.contains(section)
        VStack(alignment: .leading, spacing: 16) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { flags.toggle(section) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: section.symbol).foregroundStyle(.secondary).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title).fontWeight(.medium)
                        Text(store.summary(of: section)).font(.caption).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 16)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .accessibilityValue(open ? tr("déplié", "expanded") : tr("replié", "collapsed"))
            if open {
                VStack(alignment: .leading, spacing: 20) { content }
                    .padding(.leading, 14).padding(.bottom, 14)
            }
        }
    }
}

// MARK: - Compte Claude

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
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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

/// Connection state of the live Claude quota, as a coloured dot and a short word.
struct ClaudeLinkStatus: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let (c, t): (Color, String) = switch store.liveProblem {
        case nil: store.liveStatus == "OK" ? (EmberTokens.Colors.success, tr("Connecté", "Connected")) : (.gray, tr("En attente", "Waiting"))
        case .notInstalled: (EmberTokens.Colors.warning, tr("Introuvable", "Not found"))
        case .unavailable: (EmberTokens.Colors.danger, tr("Pas de quota", "No quota"))
        case .failed: (EmberTokens.Colors.warning, tr("Lecture impossible", "Can’t read"))
        }
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t)
        }
    }
}
