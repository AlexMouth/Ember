import SwiftUI

/// A project's spend this month against its budget.
struct ProjectBudget: Identifiable, Equatable {
    let key: String
    let name: String
    let budget: Double
    let spent: Double

    var id: String { key }
    var ratio: Double { budget > 0 ? spent / budget : 0 }
    /// Alert reached: "100", "80", or none.
    var level: String { budget <= 0 ? "" : ratio >= 1 ? "100" : ratio >= 0.8 ? "80" : "" }
    var tint: Color { ratio >= 1 ? .red : ratio >= 0.8 ? .orange : .green }
}

/// Budgets by project key, and the last alert sent for each ("yyyy-MM" and its level).
enum ProjectBudgetDisk {
    static let budgets = "projectBudgets", sent = "projectBudgetsSent"

    static func load() -> [String: Double] { UserDefaults.standard.dictionary(forKey: budgets) as? [String: Double] ?? [:] }
    static func loadSent() -> [String: String] { UserDefaults.standard.dictionary(forKey: sent) as? [String: String] ?? [:] }
}

extension Store {
    /// Budgets of the projects shown, the closest to its limit first.
    var budgetsFollowed: [ProjectBudget] {
        let budgets = projectBudgets.filter { $0.value > 0 && !hidden.projects.contains($0.key) }
        guard !budgets.isEmpty else { return [] }
        var spent: [String: Double] = [:]
        for r in monthRecords where budgets[r.projectKey] != nil { spent[r.projectKey, default: 0] += cost(r) }
        return budgets.map { ProjectBudget(key: $0.key, name: projectName($0.key), budget: $0.value, spent: spent[$0.key] ?? 0) }
            .sorted { ($0.ratio, $1.name, $1.key) > ($1.ratio, $0.name, $0.key) }
    }

    /// Sets a project's budget. 0 keeps the project in the list without following it, nil removes it.
    func setBudget(_ budget: Double?, project: String) {
        projectBudgets[project] = budget.map { max(0, $0) }
        UserDefaults.standard.set(projectBudgets, forKey: ProjectBudgetDisk.budgets)
        checkProjectBudgets()
    }

    /// Each level is told once a month for each project.
    func checkProjectBudgets() {
        let month = String(Day.string(Date()).prefix(7))
        for b in budgetsFollowed where !b.level.isEmpty {
            let state = month + " " + b.level
            guard ProjectBudgetDisk.loadSent()[b.key] != state else { continue }
            alert(Notice(title: "Ember — \(b.name) : budget \(b.level) %",
                         body: String(format: "Dépense du mois : $%.2f sur $%.0f.", b.spent, b.budget),
                         id: "budget \(state) \(b.key)")) {
                var sent = ProjectBudgetDisk.loadSent().filter { $0.value.hasPrefix(month) }
                sent[b.key] = state
                UserDefaults.standard.set(sent, forKey: ProjectBudgetDisk.sent)
            }
        }
    }
}

// MARK: - Views

/// Follow-up shown on the overview. Always about this month, whatever the period and filters.
struct ProjectBudgetsCard: View {
    let budgets: [ProjectBudget]

    var body: some View {
        Section_(title: "Budgets par projet", trailing: "Ce mois-ci") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                ForEach(budgets) { b in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(b.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle).help(b.name)
                            Spacer(minLength: 12)
                            Text("\(money(b.spent)) sur \(money(b.budget))")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                        }
                        ProgressView(value: min(b.ratio, 1)).tint(b.tint).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            })
        }
    }
}

/// Settings: one amount per project, and a menu to add one.
struct ProjectBudgetsGroup: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let all = store.allProjects
        let chosen = all.filter { store.projectBudgets[$0.key] != nil }
            .sorted { ($0.name, $0.key) < ($1.name, $1.key) }
        let others = all.filter { store.projectBudgets[$0.key] == nil }
        SettingsGroup(title: "Budgets par projet",
                      footer: "Notification à 80 % puis à 100 % de chaque budget mensuel, même sans budget général. Un projet masqué n'est pas suivi.") {
            Menu("Ajouter…") {
                ForEach(others, id: \.key) { p in Button(p.name) { store.setBudget(0, project: p.key) } }
            }
            .menuStyle(.borderlessButton).fixedSize()
            .disabled(others.isEmpty)
            .accessibilityLabel("Ajouter un budget de projet")
        } content: {
            if chosen.isEmpty {
                Text("Aucun budget par projet.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(chosen, id: \.key) { p in
                SettingsRow(symbol: "folder", title: p.name, detail: detail(p.key)) {
                    HStack(spacing: 8) {
                        TextField("Aucun", value: Binding { store.projectBudgets[p.key] ?? 0 } set: { store.setBudget($0, project: p.key) },
                                  format: .currency(code: "USD").precision(.fractionLength(0)))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 110)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Budget de \(p.name)")
                        Button { store.setBudget(nil, project: p.key) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Retirer ce budget")
                            .accessibilityLabel("Retirer le budget de \(p.name)")
                    }
                }
            }
        }
    }

    private func detail(_ key: String) -> String {
        if store.hidden.projects.contains(key) { return "Projet masqué : budget non suivi." }
        guard let b = store.budgetsFollowed.first(where: { $0.key == key }) else { return "Saisis un montant pour suivre ce projet." }
        return "\(money(b.spent)) ce mois-ci"
    }
}

/// Settings: the projects, with a switch to hide each one.
struct HiddenProjectsGroup: View {
    @EnvironmentObject var store: Store
    @StateObject private var list = ListLength()

    var body: some View {
        let all = store.allProjects
        // Hidden projects first: they are the ones that can no longer be found anywhere else.
        let sorted = all.filter { store.hidden.projects.contains($0.key) } + all.filter { !store.hidden.projects.contains($0.key) }
        let shown = sorted.prefix(max(list.count, store.hidden.projects.count))
        SettingsGroup("Projets affichés") {
            if sorted.isEmpty {
                Text("Aucun projet pour l'instant.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(shown, id: \.key) { p in
                SettingsRow(symbol: "folder", title: p.name) {
                    Toggle("Afficher \(p.name)", isOn: Binding { !store.hidden.projects.contains(p.key) }
                           set: { store.hide(project: p.key, !$0) })
                        .labelsHidden().toggleStyle(.switch)
                }
            }
            if sorted.count > shown.count {
                Button("Afficher \(min(ListLength.step, sorted.count - shown.count)) de plus") { list.count = shown.count + ListLength.step }
                    .buttonStyle(.link).frame(maxWidth: .infinity).padding(10)
            }
        }
    }
}
