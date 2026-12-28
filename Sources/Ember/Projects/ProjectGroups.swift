import SwiftUI

/// Groups of projects ("Perso", "Client A"…), by project key. A project belongs to one group at most.
enum ProjectGroupDisk {
    static let key = "projectGroups"

    static func load() -> [String: String] { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
}

enum ProjectGroups {
    struct Total: Equatable, Identifiable {
        /// The group's name; empty for the projects without a group.
        var name: String
        var cost: Double
        var projects: Int
        var id: String { name }
    }

    /// Clean group name: spaces trimmed, nil when empty.
    nonisolated static func clean(_ name: String) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// The names in use, sorted.
    nonisolated static func names(_ groups: [String: String]) -> [String] {
        Array(Set(groups.values)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Cost of each group, the most expensive first; the projects without a group last, under an empty name.
    nonisolated static func totals(_ rs: [UsageRecord], groups: [String: String], cost: (UsageRecord) -> Double) -> [Total] {
        var sums: [String: Double] = [:]
        var members: [String: Set<String>] = [:]
        for r in rs {
            let c = cost(r)
            guard c > 0 else { continue }
            let key = r.projectKey
            let g = groups[key] ?? ""
            sums[g, default: 0] += c
            members[g, default: []].insert(key)
        }
        let named = sums.filter { !$0.key.isEmpty }.map { Total(name: $0.key, cost: $0.value, projects: members[$0.key]?.count ?? 0) }
            .sorted { ($0.cost, $1.name) > ($1.cost, $0.name) }
        let rest = sums[""].map { [Total(name: "", cost: $0, projects: members[""]?.count ?? 0)] } ?? []
        return named + rest
    }

    /// The records of one group's projects.
    nonisolated static func records(_ rs: [UsageRecord], group: String, groups: [String: String]) -> [UsageRecord] {
        rs.filter { groups[$0.projectKey] == group }
    }
}

extension Store {
    var groupNames: [String] { ProjectGroups.names(projectGroups) }

    /// Puts a project in a group; nil or an empty name takes it out.
    func setGroup(_ name: String?, project: String) {
        projectGroups[project] = name.flatMap(ProjectGroups.clean)
        UserDefaults.standard.set(projectGroups, forKey: ProjectGroupDisk.key)
    }

    func groupTotals(_ rs: [UsageRecord]) -> [ProjectGroups.Total] {
        ProjectGroups.totals(rs, groups: projectGroups, cost: cost)
    }
}

// MARK: - Views

/// Overview: the period's spend, group by group.
struct ProjectGroupsCard: View {
    let totals: [ProjectGroups.Total]
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        let all = totals.reduce(0) { $0 + $1.cost }
        Section_(title: tr("Par groupe de projets", "By project group"), trailing: tr("Période affichée", "Period shown"), fold: "groups") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                ForEach(totals) { t in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(t.name.isEmpty ? tr("Sans groupe", "No group") : t.name)
                                .font(.callout.weight(.medium)).foregroundStyle(t.name.isEmpty ? EmberTokens.Colors.muted : EmberTokens.Colors.ink)
                                .lineLimit(1).truncationMode(.middle)
                            Text(tr("\(t.projects) projet\(t.projects > 1 ? "s" : "")", "\(t.projects) project\(t.projects > 1 ? "s" : "")"))
                                .font(.caption).foregroundStyle(EmberTokens.Colors.faint)
                            Spacer(minLength: 12)
                            Text(shareText(all > 0 ? t.cost / all : 0)).font(.callout.monospacedDigit()).foregroundStyle(EmberTokens.Colors.muted)
                            Text(money(t.cost)).font(.callout.weight(.semibold).monospacedDigit()).frame(minWidth: 70, alignment: .trailing)
                        }
                        shareBar(all > 0 ? t.cost / all : 0, t.name.isEmpty ? EmberTokens.Colors.muted : tint)
                    }
                    .accessibilityElement(children: .combine)
                }
            })
        }
    }
}

/// Settings: a group for each project, typed or picked among those already used.
struct ProjectGroupsGroup: View {
    @EnvironmentObject var store: Store
    @StateObject private var list = ListLength()

    var body: some View {
        let all = store.allProjects.filter { !store.hidden.projects.contains($0.key) }
        // Projects with a group first, by group, then the others.
        let grouped = all.filter { store.projectGroups[$0.key] != nil }
            .sorted { (store.projectGroups[$0.key]!, $0.name) < (store.projectGroups[$1.key]!, $1.name) }
        let sorted = grouped + all.filter { store.projectGroups[$0.key] == nil }
        let shown = sorted.prefix(max(list.count, grouped.count))
        let names = store.groupNames
        SettingsGroup(tr("Groupes de projets", "Project groups"),
                      footer: tr("Range tes projets dans des groupes (Perso, Client A…) : l'aperçu montre le total de chaque groupe, et la facture PDF peut porter sur un groupe entier.", "Sort your projects into groups (Personal, Client A…): the overview shows each group's total, and the PDF invoice can cover a whole group.")) {
            if sorted.isEmpty {
                Text(tr("Aucun projet pour l'instant.", "No project yet.")).foregroundStyle(EmberTokens.Colors.muted).frame(maxWidth: .infinity).padding(14)
            }
            ForEach(shown, id: \.key) { p in
                SettingsRow(symbol: store.projectGroups[p.key] == nil ? "folder" : "folder.fill", title: p.name) {
                    HStack(spacing: 6) {
                        TextField(tr("Aucun groupe", "No group"), text: Binding { store.projectGroups[p.key] ?? "" } set: { store.setGroup($0, project: p.key) })
                            .labelsHidden().frame(width: 150).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(tr("Groupe de \(p.name)", "Group of \(p.name)"))
                        Menu {
                            ForEach(names, id: \.self) { n in Button(n) { store.setGroup(n, project: p.key) } }
                            if store.projectGroups[p.key] != nil {
                                Divider()
                                Button(tr("Retirer du groupe", "Remove from group")) { store.setGroup(nil, project: p.key) }
                            }
                        } label: { Image(systemName: "chevron.down") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .disabled(names.isEmpty)
                            .help(tr("Choisir un groupe existant", "Pick an existing group"))
                            .accessibilityLabel(tr("Choisir le groupe de \(p.name)", "Pick the group of \(p.name)"))
                    }
                }
            }
            if sorted.count > shown.count {
                Button(tr("Afficher \(min(ListLength.step, sorted.count - shown.count)) de plus", "Show \(min(ListLength.step, sorted.count - shown.count)) more")) { list.count = shown.count + ListLength.step }
                    .buttonStyle(.link).frame(maxWidth: .infinity).padding(10)
            }
        }
    }
}
