import AppKit
import SwiftUI

/// Shown once, at the very first launch: what Ember does, the AIs found with what they already spent,
/// the menu bar, the alerts, and how to read the flame. Every choice applies at once.
/// Seen again from Settings › About.
enum Welcome {
    static let preference = "welcomeDone"
    /// Set when the welcome first shows: quitting halfway brings it back at the next launch.
    static let started = "welcomeStarted"

    enum Step: Int, CaseIterable { case hello, ais, menuBar, alerts, ready }

    /// True when this launch should show the welcome. Someone who used Ember before it existed has
    /// totals from a past scan: they already know the app, so it is marked as seen without showing.
    static func isDue(defaults: UserDefaults = .standard, hasPastScan: Bool) -> Bool {
        guard !defaults.bool(forKey: preference) else { return false }
        if hasPastScan, !defaults.bool(forKey: started) { defaults.set(true, forKey: preference); return false }
        defaults.set(true, forKey: started)
        return true
    }

    /// Budgets offered in one click, in dollars a month.
    static let budgets: [Double] = [20, 50, 100, 200]
    /// Quota left, in percent, that the quota alert starts from when it is turned on here.
    static let quotaAlert = 20

    struct FoundAI: Equatable {
        var provider: ProviderInfo
        /// Spend of the last 30 days, nil when Ember cannot count this AI.
        var cost: Double?
    }

    /// The AIs on this Mac: the ones Ember counts first, the most expensive on top.
    static func found(_ providers: [ProviderInfo], cost: (String) -> Double) -> [FoundAI] {
        providers.filter { $0.installed && $0.status != .notInstalled }
            .map { p in
                if case .active = p.status { FoundAI(provider: p, cost: cost(p.id)) } else { FoundAI(provider: p, cost: nil) }
            }
            .sorted { ($0.cost ?? -1, $1.provider.name) > ($1.cost ?? -1, $0.provider.name) }
    }
}

/// Where the tour is (`@State` does not build with the Command Line Tools alone).
final class WelcomeTour: ObservableObject {
    @Published var step: Welcome.Step
    /// The kind of day tried on the last page, see `MenuBarState.heat`.
    @Published var heat = 2
    init(step: Welcome.Step = .hello) { self.step = step }
}

struct WelcomeView: View {
    static let size = CGSize(width: 680, height: 660)

    @EnvironmentObject var store: Store
    /// Closes the window; `true` also opens the dashboard.
    private let done: (Bool) -> Void
    @StateObject private var tour: WelcomeTour
    @StateObject private var access = NoticeAccess()
    @StateObject private var login = LoginState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(step: Welcome.Step = .hello, done: @escaping (Bool) -> Void) {
        self.done = done
        _tour = StateObject(wrappedValue: WelcomeTour(step: step))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch tour.step {
                case .hello: hello
                case .ais: ais
                case .menuBar: menuBar
                case .alerts: alerts
                case .ready: ready
                }
            }
            .id(tour.step)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                               removal: .move(edge: .leading).combined(with: .opacity)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 26).padding(.top, 18)
            footer
        }
        .emberCard()
        .padding(.horizontal, 18).padding(.top, 34).padding(.bottom, 18)
        .frame(width: Self.size.width, height: Self.size.height)
        .emberInk()
        .background(AmbientBackground())
        .onAppear { access.refresh() }
        // Back from System Settings, where the permission may have changed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in access.refresh() }
    }

    // MARK: Pages

    private var hello: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
                .background { glow }
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(tr("Bienvenue dans Ember", "Welcome to Ember")).font(.ember(34))
                Text(tr("Sache ce que tes IA de code dépensent, et ce qu'il te reste.", "Know what your coding AIs spend, and what you have left."))
                    .font(.title3).foregroundStyle(EmberTokens.Colors.muted).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 12) {
                point("flame.fill", EmberTokens.Colors.accent, tr("Une flamme dans la barre des menus", "A flame in the menu bar"),
                      tr("Un clic montre la dépense du jour et les quotas.", "One click shows today's spend and the quotas."))
                point("rectangle.grid.2x2.fill", Palette.codex.color, tr("Un tableau de bord", "A dashboard"),
                      tr("Les dépenses par IA, par projet et par jour.", "Spend by AI, by project and by day."))
                point("bell.badge.fill", Palette.gemini.color, tr("Des alertes utiles", "Useful alerts"),
                      tr("Quand un quota s'épuise ou qu'une journée coûte trop.", "When a quota runs out or a day costs too much."))
            }
            .padding(18).emberCard(radius: EmberTokens.cornerRadius)
            Label(tr("Tout est calculé sur ton Mac : tes données d'usage n'en sortent pas.", "Everything is computed on your Mac: your usage data never leaves it."),
                  systemImage: "lock.shield.fill")
                .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
        }
    }

    /// The light behind the icon breathes like embers.
    private var glow: some View {
        let light = Circle()
            .fill(RadialGradient(colors: [EmberTokens.Colors.accent.opacity(0.55), .clear], center: .center, startRadius: 10, endRadius: 120))
            .frame(width: 240, height: 240)
        return Group {
            if reduceMotion || SnapshotMode.on { light } else {
                light.phaseAnimator([0.85, 1.12]) { view, size in view.scaleEffect(size).opacity(size) } animation: { _ in .easeInOut(duration: 2.2) }
            }
        }
    }

    private var ais: some View {
        let month = store.filtered(.month)
        let costs = Dictionary(grouping: month, by: \.provider).mapValues { store.totalCost($0) }
        let found = Welcome.found(store.providers) { costs[$0] ?? 0 }
        let total = found.compactMap(\.cost).reduce(0, +)
        let top = max(found.compactMap(\.cost).max() ?? 0, 0.0001)
        return VStack(spacing: 16) {
            header("sparkles", tr("Tes IA sont déjà là", "Your AIs are already here"),
                   tr("Rien à brancher : Ember lit les journaux qu'elles laissent sur ton Mac.", "Nothing to connect: Ember reads the logs they leave on your Mac."))
            if found.isEmpty && (store.refreshing || store.lastRefresh == nil) {
                ReadingPage()
            } else if found.isEmpty {
                Text(tr("Aucune IA pour l'instant. Dès que tu en utilises une, elle apparaît toute seule.",
                        "No AI yet. As soon as you use one, it shows up by itself."))
                    .foregroundStyle(EmberTokens.Colors.muted).padding(16).frame(maxWidth: .infinity).emberCard(radius: EmberTokens.cornerRadius)
            } else {
                if total > 0 {
                    VStack(spacing: 2) {
                        Text(money(total)).font(EmberTokens.Typography.heroNumber).monospacedDigit().rollingNumber(money(total))
                        Text(tr("sur les 30 derniers jours", "over the last 30 days")).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                    }
                    .accessibilityElement(children: .combine)
                }
                let rows = VStack(spacing: 0) {
                    ForEach(Array(found.enumerated()), id: \.element.provider.id) { i, ai in
                        if i > 0 { Hairline().padding(.leading, 44) }
                        aiRow(ai, top: top)
                    }
                }
                Group {
                    if found.count > 5 { ScrollView { rows }.frame(height: 210) } else { rows }
                }
                .clipShape(RoundedRectangle(cornerRadius: EmberTokens.cornerRadius, style: .continuous))
                .emberCard(radius: EmberTokens.cornerRadius)
            }
            if total > 0 {
                Text(tr("Les montants sont le prix qu'auraient coûté ces tokens payés à l'usage, même si tu as un abonnement.",
                        "Amounts are what these tokens would have cost paid per use, even if you have a subscription."))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func aiRow(_ ai: Welcome.FoundAI, top: Double) -> some View {
        HStack(spacing: 10) {
            ProviderIcon(id: ai.provider.id, symbol: ai.provider.symbol, size: 22)
            Text(ai.provider.name).font(.body.weight(.medium)).lineLimit(1).frame(width: 130, alignment: .leading)
            if let cost = ai.cost {
                shareBar(cost / top, color(for: ai.provider.id))
                Text(money(cost)).monospacedDigit().frame(width: 84, alignment: .trailing)
            } else {
                Spacer()
                Label(tr("Vue, sans compteur", "Seen, no counter"), systemImage: "eye").font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var menuBar: some View {
        VStack(spacing: 14) {
            header("menubar.rectangle", tr("Ta barre des menus", "Your menu bar"),
                   tr("Que veux-tu voir à côté de la flamme ?", "What do you want next to the flame?"))
            MenuBarPreview()
            HStack(spacing: 10) {
                mode("auto", "wand.and.stars", tr("Automatique", "Automatic"), tr("Quota, sinon dépense", "Quota, else spend"))
                mode("quota", "gauge.with.dots.needle.50percent", tr("Quota", "Quota"), tr("Ce qu'il te reste", "What you have left"))
                mode("cost", "dollarsign.circle", tr("Dépense", "Spend"), tr("Celle du jour", "Today's"))
                mode("icon", "flame", tr("Flamme seule", "Flame only"), tr("Aucun chiffre", "No number"))
            }
            VStack(spacing: 0) {
                toggle("dock.rectangle", tr("Afficher Ember dans le Dock", "Show Ember in the Dock"),
                       tr("Un clic sur l'icône ouvre le tableau de bord.", "Click the icon to open the dashboard."), store.$dockIcon)
                Hairline().padding(.leading, 44)
                toggle("power", tr("Ouvrir Ember à l'ouverture de session", "Open Ember at login"),
                       tr("Sans fenêtre, juste la flamme.", "With no window, just the flame."), $login.enabled)
            }
            .emberCard(radius: EmberTokens.cornerRadius)
        }
    }

    private func mode(_ id: String, _ symbol: String, _ title: String, _ detail: String) -> some View {
        let on = store.menuMode == id
        return Button { store.menuMode = id } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.title3).foregroundStyle(on ? EmberTokens.Colors.accent : EmberTokens.Colors.muted).frame(height: 22)
                Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Selected(on: on))
    }

    private var alerts: some View {
        VStack(spacing: 14) {
            header("bell.badge.fill", tr("Pas de mauvaise surprise", "No bad surprise"),
                   tr("Ember te prévient avant que ça coince. Tout se change plus tard dans les Réglages.",
                      "Ember warns you before you get stuck. You can change it all later in Settings."))
            permission
            VStack(spacing: 0) {
                toggle("gauge.with.dots.needle.33percent", tr("Quota presque épuisé", "Quota almost used up"),
                       tr("Quand il reste \(store.quotaAlert > 0 ? store.quotaAlert : Welcome.quotaAlert) % avant la limite.",
                          "When \(store.quotaAlert > 0 ? store.quotaAlert : Welcome.quotaAlert)% is left before the limit."),
                       Binding { store.quotaAlert > 0 } set: { store.quotaAlert = $0 ? Welcome.quotaAlert : 0 })
                Hairline().padding(.leading, 44)
                toggle("chart.line.uptrend.xyaxis", tr("Journée inhabituelle", "Unusual day"),
                       tr("Quand tu dépenses 3 fois plus que d'habitude.", "When you spend 3 times more than usual."), store.$unusualAlert)
            }
            .emberCard(radius: EmberTokens.cornerRadius)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("Budget par mois", "Monthly budget")).font(.body.weight(.semibold))
                    Spacer()
                    if store.monthCost > 0 {
                        Text(tr("Déjà \(money(store.monthCost)) ce mois-ci", "\(money(store.monthCost)) so far this month"))
                            .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
                    }
                }
                HStack(spacing: 8) {
                    budget(tr("Aucun", "None"), 0)
                    ForEach(Welcome.budgets, id: \.self) { budget(amount($0, digits: 0), $0) }
                    TextField(tr("Autre montant", "Other amount"),
                              value: Binding { Welcome.budgets.contains(store.monthlyBudget) || store.monthlyBudget <= 0 ? nil : Currency.current.shown(store.monthlyBudget) }
                                  set: { if let v = $0 { store.monthlyBudget = max(Currency.current.stored(v), 0) } },
                              format: Currency.current.field, prompt: Text(tr("Autre", "Other")))
                        .emberField().controlSize(.large).frame(width: 86)
                }
            }
            .padding(14).emberCard(radius: EmberTokens.cornerRadius)
        }
    }

    /// macOS shows its own question only once, so it is asked on a click and never by surprise.
    private var permission: some View {
        HStack(spacing: 12) {
            let allowed = access.state == .allowed, refused = access.state == .refused
            Image(systemName: allowed ? "checkmark.circle.fill" : refused ? "bell.slash.fill" : "bell.fill").font(.title2)
                .foregroundStyle(allowed ? EmberTokens.Colors.success : refused ? EmberTokens.Colors.warning : EmberTokens.Colors.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(allowed ? tr("Notifications autorisées", "Notifications allowed")
                     : refused ? tr("Notifications bloquées par macOS", "Notifications blocked by macOS")
                     : tr("Autoriser les notifications", "Allow notifications")).font(.body.weight(.semibold))
                Text(allowed ? tr("Ember peut te prévenir.", "Ember can warn you.")
                     : refused ? tr("Active-les pour Ember dans les Réglages Système.", "Turn them on for Ember in System Settings.")
                     : tr("Sans elles, Ember ne peut pas te prévenir.", "Without them, Ember can't warn you."))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
            Spacer()
            if refused {
                Button(tr("Ouvrir les réglages", "Open settings")) { Notifier.openSystemSettings() }.emberSoft()
            } else if !allowed {
                Button(tr("Autoriser", "Allow")) { access.ask() }.emberProminent()
            }
        }
        .padding(14).emberCard(radius: EmberTokens.cornerRadius)
    }

    private func budget(_ label: String, _ value: Double) -> some View {
        let on = value == 0 ? store.monthlyBudget <= 0 : store.monthlyBudget == value
        return Button {
            commitField()
            store.monthlyBudget = value
        } label: {
            Text(label).font(.body.weight(on ? .semibold : .regular)).monospacedDigit().lineLimit(1)
                .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Selected(on: on, radius: 10))
    }

    private var ready: some View {
        VStack(spacing: 14) {
            header("flame.fill", tr("C'est prêt", "All set"),
                   tr("La flamme grandit avec ta journée. Clique sur une journée pour essayer.", "The flame grows with your day. Click a day to try it."))
            MenuBarPreview(example: Self.example(heat: tour.heat))
            HStack(spacing: 8) {
                ForEach(0..<FlameIcon.sizes.count, id: \.self) { day($0) }
            }
            VStack(alignment: .leading, spacing: 10) {
                point("cursorarrow.click", EmberTokens.Colors.accent, tr("Clique sur la flamme", "Click the flame"),
                      tr("Ta journée et tes quotas, en un coup d'œil.", "Your day and your quotas, at a glance."))
                point("magnifyingglass", Palette.codex.color, tr("⌘K dans le tableau de bord", "⌘K in the dashboard"),
                      tr("Retrouve une conversation, un projet ou un réglage.", "Find a conversation, a project or a setting."))
                point("questionmark.circle", Palette.gemini.color, tr("Un « ? » sur les cartes", "A “?” on the cards"),
                      tr("Explique en une phrase ce qu'elles montrent.", "Explains in one sentence what they show."))
            }
            .padding(16).emberCard(radius: EmberTokens.cornerRadius)
        }
    }

    /// The menu bar on a day of that kind, with made-up amounts.
    static func example(heat: Int) -> MenuBarState {
        let spend: [Double] = [0, 3, 10, 18, 34]
        let h = min(max(heat, 0), spend.count - 1)
        return MenuBarState(text: amount(spend[h], digits: 0), level: MenuBarState.heatLevel(h), heat: h)
    }

    private func day(_ h: Int) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { tour.heat = h } } label: {
            VStack(spacing: 6) {
                if let img = FlameIcon.image(level: MenuBarState.heatLevel(h), heat: h) {
                    Image(nsImage: img).renderingMode(MenuBarState.heatLevel(h) == nil ? .template : .original)
                        .resizable().scaledToFit().frame(height: 26)
                }
                Text(heatName(h)).font(.caption).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Selected(on: tour.heat == h))
    }

    // MARK: Pieces

    private var footer: some View {
        ZStack {
            HStack(spacing: 7) {
                ForEach(Welcome.Step.allCases, id: \.self) { s in
                    Capsule().fill(s == tour.step ? EmberTokens.Colors.accent : EmberTokens.Colors.quiet)
                        .frame(width: s == tour.step ? 18 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Étape \(tour.step.rawValue + 1) sur \(Welcome.Step.allCases.count)", "Step \(tour.step.rawValue + 1) of \(Welcome.Step.allCases.count)"))
            HStack {
                if let back = Welcome.Step(rawValue: tour.step.rawValue - 1) {
                    Button(tr("Retour", "Back")) { go(back) }.emberSoft().controlSize(.large)
                } else {
                    Button(tr("Passer", "Skip")) { finish(open: false) }.buttonStyle(.plain).foregroundStyle(EmberTokens.Colors.muted)
                }
                Spacer()
                Button(tour.step == .hello ? tr("Commencer", "Get started") : tour.step == .ready ? tr("Ouvrir Ember", "Open Ember") : tr("Continuer", "Continue")) { forward() }
                    .emberProminent().controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 20)
    }

    /// An amount still being typed is only saved once its field loses the keyboard.
    private func commitField() { NSApp.keyWindow?.makeFirstResponder(nil) }

    private func go(_ s: Welcome.Step) {
        commitField()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)) { tour.step = s }
    }

    /// Reads the page when pressed: the Return shortcut keeps the action of the page it was first drawn on.
    private func forward() {
        if let next = Welcome.Step(rawValue: tour.step.rawValue + 1) { go(next) } else { finish(open: true) }
    }

    private func finish(open: Bool) {
        commitField()
        UserDefaults.standard.set(true, forKey: Welcome.preference)
        done(open)
    }

    private func heatName(_ h: Int) -> String {
        switch h {
        case 0: tr("Rien encore", "Nothing yet")
        case 1: tr("Calme", "Calm")
        case 2: tr("Habituelle", "Usual")
        case 3: tr("Chargée", "Busy")
        default: tr("3× d'habitude", "3× usual")
        }
    }

    private func header(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 28, weight: .semibold)).foregroundStyle(EmberTokens.Colors.accent).accessibilityHidden(true)
            Text(title).font(EmberTokens.Typography.verdict).accessibilityAddTraits(.isHeader)
            Text(text).multilineTextAlignment(.center).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func point(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                Text(text).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func toggle(_ symbol: String, _ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(EmberTokens.Colors.accent).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
            Spacer()
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

/// A card that can be picked, outlined when it is.
private struct Selected: ViewModifier {
    var on: Bool
    var radius: CGFloat = 12
    func body(content: Content) -> some View {
        content.emberCard(radius: radius, tint: on ? EmberTokens.Colors.accent : nil)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(on ? EmberTokens.Colors.accent : EmberTokens.Colors.track, lineWidth: on ? 1.5 : 1))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
