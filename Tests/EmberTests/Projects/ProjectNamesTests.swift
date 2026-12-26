import Foundation
import Testing

@testable import Ember

@Suite struct ProjectNamesTests {
    private func record(_ provider: String, _ project: String, _ key: String, _ n: Int = 1) -> UsageRecord {
        UsageRecord(provider: provider, model: "m", project: project, day: "2026-05-01", input: n, projectKey: key)
    }

    @Test func sameNameShowsJustEnoughParents() {
        let n = ProjectNames(["/a/client/site", "/a/perso/site", "/b/perso/site", "/x/solo", home, home + "/api", "/w/y/api", "—"])
        #expect(n.label("/a/client/site") == "client/site")
        #expect(n.label("/a/perso/site") == "a/perso/site" && n.label("/b/perso/site") == "b/perso/site")
        #expect(n.label("/x/solo") == "solo" && n.label(home) == "~" && n.label("—") == "—")
        #expect(n.label(home + "/api") == "~/api" && n.label("/w/y/api") == "y/api")   // not the account's name
        // One path ends with the whole other one.
        let nested = ProjectNames(["/a/app", "/b/a/app", "/app"])
        #expect(Set(["/a/app", "/b/a/app", "/app"].map(nested.label)).count == 3)
    }

    @Test func usageWithoutAFolderJoinsTheOnlyOneOfThatName() {
        let one = Store.namingProjects([record("claude", "site", "site", 1), record("claude", "site", "/a/site", 2),
                                        record("codex", "site", "/a/site", 4), record("cursor", "cursor", "cursor")])
        let site = one.filter { $0.project == "site" }
        #expect(site.allSatisfy { $0.projectKey == "/a/site" } && site.count == 2)   // one per AI, merged by day
        #expect(site.first { $0.provider == "claude" }?.input == 3)
        #expect(Store.breakdown(one, by: \.projectKey, name: \.project) { Double($0.input) }.map(\.name) == ["site", "cursor"])

        let two = Store.namingProjects([record("claude", "site", "site"), record("claude", "site", "/a/site"),
                                        record("claude", "site", "/b/site"), record("cursor", "cursor", "cursor"),
                                        record("claude", "cursor", "/a/cursor")])
        #expect(Set(two.map(\.project)) == ["site (dossier inconnu)", "a/site", "b/site", "cursor (dossier inconnu)", "cursor"])
        #expect(Set(two.map(\.id)).count == two.count)
    }

    @Test func aTrailingSlashIsTheSameFolder() {
        #expect(ProjectNames.key(dir: "/a/site/", name: "site") == "/a/site")
        #expect(ProjectNames.key(dir: "/", name: "/") == "/")
        #expect(ProjectNames.key(dir: nil, name: "site") == "site")
        #expect(ProjectNames.key(dir: "", name: "—") == "—")
    }

    @Test func entriesKeepTheirFolderUpToTheRecordsAndSessions() {
        func e(_ k: String, _ dir: String?, _ ts: Double, _ s: String) -> Entry {
            Entry(key: k, ts: ts, model: "claude-sonnet-4-5", project: "site", input: 1, output: 0, cacheRead: 0, cacheWrite: 0,
                  session: s, dir: dir)
        }
        let es = [e("1", "/a/site", 1, "s1"), e("2", "/b/site", 2, "s2"), e("3", nil, 3, "s3")]
        let (recs, _) = Store.aggregate([(ClaudeCode(), ScanOutput(entries: es))])
        #expect(Set(recs.map(\.project)) == ["a/site", "b/site", "site (dossier inconnu)"])
        let sessions = SessionInfo.all(from: es, names: ProjectNames(recs.map(\.projectKey)))
        #expect(sessions.map(\.project) == ["site (dossier inconnu)", "b/site", "a/site"])
    }
}
