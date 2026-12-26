import AppKit
import SwiftUI

/// Shown once, at the very first launch: what Ember does, the AIs found on this Mac, a monthly budget,
/// and how to read the flame. Seen again from Settings › About.
enum Welcome {
    static let preference = "welcomeDone"

    /// True when this launch should show the welcome. Someone who used Ember before it existed has
    /// totals from a past scan: they already know the app, so it is marked as seen without showing.
    static func isDue(defaults: UserDefaults = .standard, hasPastScan: Bool) -> Bool {
        guard !defaults.bool(forKey: preference) else { return false }
        if hasPastScan { defaults.set(true, forKey: preference); return false }
        return true
    }

    /// Budgets offered in one click, in dollars a month.
    static let budgets: [Double] = [20, 50, 100, 200]
}

/// Where the tour is (`@State` does not build with the Command Line Tools alone).
final class WelcomeTour: ObservableObject {
    @Published var page = 0
    @Published var budget: Double?
}

struct WelcomeView: View {
    @EnvironmentObject var store: Store
    /// Closes the window; `true` also opens the dashboard.
    var done: (Bool) -> Void
    @StateObject private var tour = WelcomeTour()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pages = 4

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch tour.page {
                case 0: hello
                case 1: ais
                case 2: budgetPage
                default: flame
                }
            }
            .id(tour.page)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                               removal: .move(edge: .leading).combined(with: .opacity)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 36).padding(.top, 34)
            footer
        }
        .frame(width: 560, height: 470)
        .background(AmbientBackground(strength: 0.9))
        .onAppear { tour.budget = store.monthlyBudget > 0 ? store.monthlyBudget : nil }
    }

    // MARK: Pages

    private var hello: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text(tr("Bienvenue dans Ember", "Welcome to Ember")).font(.largeTitle.weight(.bold))
            Text(tr("Ember suit ce que tes IA de code dépensent, jour après jour. Tout est calculé sur ton Mac : rien n'est envoyé ailleurs.",
                    "Ember tracks what your coding AIs spend, day after day. Everything is computed on your Mac: nothing is sent anywhere."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                point("flame.fill", EmberTokens.Colors.accent, tr("Une flamme dans la barre des menus", "A flame in the menu bar"),
                      tr("Un clic montre la dépense du jour et les quotas.", "One click shows today's spend and the quotas."))
                point("rectangle.grid.2x2.fill", .indigo, tr("Un tableau de bord", "A dashboard"),
                      tr("Les dépenses par IA, par projet et par jour.", "Spend by AI, by project and by day."))
                point("bell.badge.fill", .pink, tr("Des alertes utiles", "Useful alerts"),
                      tr("Quand un quota s'épuise ou qu'une journée coûte trop.", "When a quota runs out or a day costs too much."))
            }
            .padding(16).emberCard(radius: 14)
        }
    }

    private var ais: some View {
        let found = store.providers.filter { $0.status != .notInstalled && $0.installed }
        let tracked = found.filter { if case .active = $0.status { true } else { false } }
        return VStack(spacing: 14) {
            header("sparkles", tr("Tes IA", "Your AIs"),
                   found.isEmpty ? tr("Ember cherche les IA installées sur ce Mac.", "Ember looks for the AIs installed on this Mac.")
                                 : tr("\(found.count) IA trouvées sur ce Mac, dont \(tracked.count) dont Ember peut calculer la dépense.",
                                      "\(found.count) AIs found on this Mac, \(tracked.count) of which Ember can work out the spend of."))
            if store.lastRefresh == nil && found.isEmpty {
                ReadingPage()
            } else if found.isEmpty {
                Text(tr("Aucune IA pour l'instant. Dès que tu en utilises une, elle apparaît toute seule.",
                        "No AI yet. As soon as you use one, it shows up by itself."))
                    .foregroundStyle(.secondary).padding(16).frame(maxWidth: .infinity).emberCard(radius: 14)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Divider().padding(.leading, 44) }
                            aiRow(p)
                        }
                    }
                }
                .frame(maxHeight: 220)
                .emberCard(radius: 14)
            }
            Text(tr("Les montants sont le prix qu'auraient coûté ces tokens payés à l'usage, même avec un abonnement.",
                    "Amounts are what these tokens would have cost paid per use, even with a subscription."))
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
    }

    private func aiRow(_ p: ProviderInfo) -> some View {
        let tracked = if case .active = p.status { true } else { false }
        return HStack(spacing: 10) {
            ProviderIcon(id: p.id, symbol: p.symbol, size: 22)
            Text(p.name).font(.body.weight(.medium))
            Spacer()
            Label(tracked ? tr("Suivie", "Tracked") : tr("Vue, sans compteur", "Seen, no counter"),
                  systemImage: tracked ? "checkmark.circle.fill" : "eye")
                .font(.caption).foregroundStyle(tracked ? AnyShapeStyle(EmberTokens.Colors.success) : AnyShapeStyle(.secondary))
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var budgetPage: some View {
        VStack(spacing: 14) {
            header("target", tr("Un budget par mois ?", "A monthly budget?"),
                   tr("Ember te prévient à 80 % puis à 100 %, et dit si le mois finira au-dessus. Tu peux le changer à tout moment dans les Réglages.",
                      "Ember warns you at 80% then 100%, and says if the month will end above it. You can change it any time in Settings."))
            HStack(spacing: 10) {
                ForEach(Welcome.budgets, id: \.self) { b in
                    choice(money(b), selected: tour.budget == b) { tour.budget = b }
                }
            }
            HStack(spacing: 10) {
                Text(tr("Autre montant", "Other amount")).foregroundStyle(.secondary)
                TextField(tr("Montant", "Amount"), value: Binding { tour.budget.map(Currency.current.shown) } set: { tour.budget = $0.map(Currency.current.stored) }, format: Currency.current.field)
                    .textFieldStyle(.roundedBorder).frame(width: 110)
            }
            choice(tr("Pas de budget", "No budget"), selected: tour.budget == nil || tour.budget == 0, wide: true) { tour.budget = nil }
            if store.monthCost > 0 {
                Text(tr("Ce mois-ci, tu en es à \(money(store.monthCost)).", "This month so far: \(money(store.monthCost))."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var flame: some View {
        VStack(spacing: 16) {
            header("flame.fill", tr("La flamme vit avec ta journée", "The flame lives with your day"),
                   tr("Elle grandit avec la dépense du jour, comparée à une journée habituelle.",
                      "It grows with today's spend, next to a usual day."))
            HStack(alignment: .bottom, spacing: 18) {
                ForEach(0..<AppDelegate.heatSizes.count, id: \.self) { h in
                    VStack(spacing: 8) {
                        if let img = AppDelegate.flame(level: MenuBarState.heatLevel(h), heat: h) {
                            Image(nsImage: img).renderingMode(MenuBarState.heatLevel(h) == nil ? .template : .original)
                                .resizable().scaledToFit().frame(height: 34)
                        }
                        Text(heatName(h)).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .frame(width: 80)
                    }
                }
            }
            .padding(.vertical, 16).padding(.horizontal, 12).frame(maxWidth: .infinity).emberCard(radius: 14)
            VStack(alignment: .leading, spacing: 8) {
                point("cursorarrow.click", EmberTokens.Colors.accent, tr("Clique sur la flamme", "Click the flame"),
                      tr("pour voir la journée, les quotas et ouvrir le tableau de bord.", "to see the day, the quotas and open the dashboard."))
                point("questionmark.circle", .indigo, tr("Un « ? » sur chaque carte", "A “?” on each card"),
                      tr("explique ce qu'elle montre, en une phrase.", "explains what it shows, in one sentence."))
            }
        }
    }

    // MARK: Pieces

    private var footer: some View {
        HStack {
            if tour.page > 0 {
                Button(tr("Retour", "Back")) { go(tour.page - 1) }.emberGlass().controlSize(.large)
            } else {
                Button(tr("Passer", "Skip")) { finish(open: false) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 7) {
                ForEach(0..<pages, id: \.self) { i in
                    Capsule().fill(i == tour.page ? EmberTokens.Colors.accent : Color.primary.opacity(0.2))
                        .frame(width: i == tour.page ? 18 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Étape \(tour.page + 1) sur \(pages)", "Step \(tour.page + 1) of \(pages)"))
            Spacer()
            if tour.page < pages - 1 {
                Button(tr("Continuer", "Continue")) { go(tour.page + 1) }.emberProminent().controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(tr("Ouvrir Ember", "Open Ember")) { finish(open: true) }.emberProminent().controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 20)
    }

    private func go(_ p: Int) {
        if tour.page == 2 { saveBudget() }
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)) { tour.page = p }
    }

    private func saveBudget() { store.monthlyBudget = max(tour.budget ?? 0, 0) }

    private func finish(open: Bool) {
        if tour.page >= 2 { saveBudget() }
        UserDefaults.standard.set(true, forKey: Welcome.preference)
        done(open)
    }

    private func heatName(_ h: Int) -> String {
        switch h {
        case 0: tr("Rien encore", "Nothing yet")
        case 1: tr("Journée calme", "Calm day")
        case 2: tr("Journée habituelle", "Usual day")
        case 3: tr("Journée chargée", "Busy day")
        default: tr("3× d'habitude", "3× usual")
        }
    }

    private func header(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(EmberTokens.Colors.accent)
            Text(title).font(.title.weight(.bold))
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func point(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 20)
            (Text(title).fontWeight(.semibold) + Text(" — " + text).foregroundStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func choice(_ label: String, selected: Bool, wide: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.body.weight(selected ? .semibold : .regular)).monospacedDigit()
                .frame(minWidth: wide ? 200 : 76).padding(.vertical, 9).padding(.horizontal, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .emberCard(radius: 10, tint: selected ? EmberTokens.Colors.accent : nil)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? EmberTokens.Colors.accent : .clear, lineWidth: 1.5))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
