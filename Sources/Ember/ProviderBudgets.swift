import SwiftUI

/// Budgets by AI id ("claude", "codex"…), and the last alert sent for each ("yyyy-MM" and its level).
enum ProviderBudgetDisk {
    static let budgets = "providerBudgets", sent = "providerBudgetsSent"

    static func load() -> [String: Double] { UserDefaults.standard.dictionary(forKey: budgets) as? [String: Double] ?? [:] }
    static func loadSent() -> [String: String] { UserDefaults.standard.dictionary(forKey: sent) as? [String: String] ?? [:] }
}

extension Store {
    /// Every AI Ember knows, hidden or not, in the usual order.
    var budgetProviders: [ProviderInfo] { all.providers.filter { $0.installed || providerBudgets[$0.id] != nil || $0.status != .notInstalled } }

    /// Budgets of the AIs shown, the closest to its limit first.
    var providerBudgetsFollowed: [ProjectBudget] {
        let budgets = providerBudgets.filter { $0.value > 0 && !hidden.providers.contains($0.key) }
        guard !budgets.isEmpty else { return [] }
        var spent: [String: Double] = [:]
        for r in monthRecords where budgets[r.provider] != nil { spent[r.provider, default: 0] += cost(r) }
        return budgets.map { ProjectBudget(key: $0.key, name: providerName($0.key), budget: $0.value, spent: spent[$0.key] ?? 0) }
            .sorted { ($0.ratio, $1.name, $1.key) > ($1.ratio, $0.name, $0.key) }
    }

    /// Sets an AI's budget. 0 keeps the AI in the list without following it, nil removes it.
    func setBudget(_ budget: Double?, provider: String) {
        providerBudgets[provider] = budget.map { max(0, $0) }
        UserDefaults.standard.set(providerBudgets, forKey: ProviderBudgetDisk.budgets)
        checkProviderBudgets()
    }

    /// Each level is told once a month for each AI.
    func checkProviderBudgets() {
        let month = String(Day.string(Date()).prefix(7))
        for b in providerBudgetsFollowed where !b.level.isEmpty {
            let state = month + " " + b.level
            guard ProviderBudgetDisk.loadSent()[b.key] != state else { continue }
            alert(Notice(title: tr("Ember — \(b.name) : budget \(b.level) %", "Ember — \(b.name): budget \(b.level)%"),
                         body: tr("Dépense du mois : \(dollars(b.spent, digits: 2)) sur \(dollars(b.budget, digits: 0)).", "Month spend: \(dollars(b.spent, digits: 2)) of \(dollars(b.budget, digits: 0))."),
                         id: "ai budget \(state) \(b.key)")) {
                var sent = ProviderBudgetDisk.loadSent().filter { $0.value.hasPrefix(month) }
                sent[b.key] = state
                UserDefaults.standard.set(sent, forKey: ProviderBudgetDisk.sent)
            }
        }
    }
}

/// Settings: one amount per AI, and a menu to add one.
struct ProviderBudgetsGroup: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let all = store.budgetProviders
        let chosen = all.filter { store.providerBudgets[$0.id] != nil }
        let others = all.filter { store.providerBudgets[$0.id] == nil }
        SettingsGroup(title: tr("Budgets par IA", "AI budgets"),
                      footer: tr("Notification à 80 % puis à 100 % du budget mensuel de chaque IA, même sans budget général. Une IA masquée n'est pas suivie.", "Notification at 80% then 100% of each AI's monthly budget, even without an overall budget. A hidden AI isn't tracked.")) {
            Menu(tr("Ajouter…", "Add…")) {
                ForEach(others) { p in Button(p.name) { store.setBudget(0, provider: p.id) } }
            }
            .menuStyle(.borderlessButton).fixedSize()
            .disabled(others.isEmpty)
            .accessibilityLabel(tr("Ajouter un budget d'IA", "Add an AI budget"))
        } content: {
            if chosen.isEmpty {
                Text(tr("Aucun budget par IA.", "No AI budget.")).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(chosen) { p in
                SettingsRow(symbol: p.symbol, title: p.name, detail: detail(p.id)) {
                    HStack(spacing: 8) {
                        TextField(tr("Aucun", "None"), value: Binding { store.providerBudgets[p.id] ?? 0 } set: { store.setBudget($0, provider: p.id) },
                                  format: .currency(code: "USD").presentation(.narrow).precision(.fractionLength(0)).locale(Lang.locale))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(tr("Budget de \(p.name)", "Budget for \(p.name)"))
                        Button { store.setBudget(nil, provider: p.id) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help(tr("Retirer ce budget", "Remove this budget"))
                            .accessibilityLabel(tr("Retirer le budget de \(p.name)", "Remove the budget for \(p.name)"))
                    }
                }
            }
        }
    }

    private func detail(_ id: String) -> String {
        if store.hidden.providers.contains(id) { return tr("IA masquée : budget non suivi.", "Hidden AI: budget not tracked.") }
        guard let b = store.providerBudgetsFollowed.first(where: { $0.key == id }) else { return tr("Saisis un montant pour suivre cette IA.", "Enter an amount to track this AI.") }
        return tr("\(money(b.spent)) ce mois-ci", "\(money(b.spent)) this month")
    }
}
