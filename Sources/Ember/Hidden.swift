import Foundation

/// Everything the last scan found, hidden or not.
struct Scan {
    var records: [UsageRecord] = []
    var hours: [HourBucket] = []
    var providers: [ProviderInfo] = []
    /// Conversations of every agent that tells them apart, most recent first.
    var sessions: [SessionInfo] = []

    func without(_ hidden: Hidden) -> Scan {
        guard !hidden.isEmpty else { return self }
        return Scan(records: records.filter { !hidden.hides($0.provider, $0.projectKey) },
                    hours: hours.filter { !hidden.hides($0.provider, $0.projectKey) },
                    providers: providers.filter { !hidden.providers.contains($0.id) },
                    sessions: sessions.filter { !hidden.hides($0.provider, $0.projectKey) })
    }
}

/// Agents and projects left out of everything Ember shows, counts and warns about. They are still read and kept.
struct Hidden: Codable, Equatable {
    var providers: Set<String> = []
    var projects: Set<String> = []  // keys, see `ProjectNames`

    var isEmpty: Bool { providers.isEmpty && projects.isEmpty }

    func hides(_ provider: String, _ project: String) -> Bool {
        providers.contains(provider) || projects.contains(project)
    }

    static let key = "hidden"

    static func load() -> Hidden {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Hidden.self, from: $0) } ?? Hidden()
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Hidden.key) }
    }
}

// MARK: - Projects in the settings

extension Store {
    /// Every project, hidden or not, most expensive first. Those with a setting but no usage left come last,
    /// so the setting can still be removed.
    var allProjects: [Breakdown] {
        let used = breakdown(all.records, by: \.projectKey, name: \.project)
        let known = Set(used.map(\.key))
        let others = hidden.projects.union(projectBudgets.keys).subtracting(known)
            .map { Breakdown(key: $0, name: projectName($0)) }.sorted { $0.name < $1.name }
        return (used + others).map { p in
            var p = p
            if p.name.isEmpty { p.name = "—" }
            return p
        }
    }
}
