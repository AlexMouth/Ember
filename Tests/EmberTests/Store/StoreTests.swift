import Combine
import Foundation
import Testing

@testable import Ember

/// What the store keeps, shows and sends. `StoreAlertTests`, `StoreBudgetTests` and `StoreReportTests` extend this
/// suite instead of adding theirs: these tests share preferences, so they must run one after the other.
@Suite(.serialized) @MainActor struct StoreTests {
    func sample(_ n: Int) -> QuotaSample {
        QuotaSample(provider: "p", label: "5 h", t: Double(n), used: Double(n % 100), resets: 1e9, src: "live")
    }

    @Test func diskKeepsTheLastVersion() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        #expect(disk.load().isEmpty)
        // Big writes first: run side by side, they would finish after the small ones.
        for n in stride(from: 4000, through: 0, by: -200) {
            var x = sample(0)
            x.used = Double(n)
            disk.save([x] + (1...(n + 1)).map(sample), now: Date(timeIntervalSince1970: 0))
        }
        disk.wait()
        #expect(disk.load().first { $0.key == sample(0).key }?.used == 0)
    }

    struct Refused: Error {}

    @Test func undecodableQuotaHistoryIsSetAside() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let broken = Data("[{\"provider\":".utf8)
        try broken.write(to: disk.url)
        #expect(disk.load().isEmpty)
        disk.save([sample(1)], now: Date(timeIntervalSince1970: 0))
        disk.wait()
        #expect(disk.load() == [sample(1)])
        #expect(disk.files.count == 2)
        #expect(try Data(contentsOf: #require(disk.files.last)) == broken)

        #expect(disk.reset { if $0 == disk.url { throw Refused() }; try FileManager.default.removeItem(at: $0) } == (false, false))
        #expect(disk.files == [disk.url] && disk.load() == [sample(1)])
        #expect(disk.reset(remove: FileManager.default.removeItem(at:)) == (true, true))
        #expect(disk.load().isEmpty)
    }

    @Test func unreadableQuotaHistoryIsKeptThenMerged() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let now = Date().timeIntervalSince1970
        func reading(_ ago: Double) -> QuotaSample {
            QuotaSample(provider: "p", label: "5 h", t: now - ago, used: ago, resets: now + 3600, src: "live")
        }
        disk.save([reading(60), reading(QuotaSample.kept + 60)])
        disk.wait()
        let access = { (mode: Int) in try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: disk.url.path) }
        try access(0o000)
        let store = Store(disk: disk, start: false)
        store.merge([reading(30)])
        store.flushAndWait()
        try access(0o600)
        #expect(Set(disk.load()) == [reading(60), reading(QuotaSample.kept + 60)])
        // The failed write is tried again without a new reading, and what could not be loaded comes back.
        for _ in 0..<200 where Set(disk.load()) != [reading(60), reading(30)] {
            store.flushAndWait()
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(Set(disk.load()) == [reading(60), reading(30)])
        for _ in 0..<200 where store.quotaSamples.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Set(store.quotaSamples) == [reading(60), reading(30)])
    }

    @Test func erasingKeepsOnScreenWhatIsStillOnDisk() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let disk = QuotaDisk(url: dir.appendingPathComponent("quota.json"))
        let store = Store(disk: disk, start: false)
        let now = Date().timeIntervalSince1970
        store.merge([QuotaSample(provider: "p", label: "5 h", t: now, used: 10, resets: now + 3600, src: "live")])
        store.flushAndWait()
        #expect(store.resettableBytes() > 0)
        #expect(!store.resetHistory { _ in throw Refused() })
        #expect(store.quotas.count == 1 && disk.load().count == 1)
        #expect(store.resetHistory(remove: FileManager.default.removeItem(at:)))
        store.flushAndWait()
        #expect(store.quotas.isEmpty && disk.load().isEmpty && store.resettableBytes() == 0)
    }

    /// Puts back the preferences of the test process that the store writes.
    func keepingPreferences(_ body: () -> Void) {
        let keys = ["alertedQuotas", "quotaAlert", "quotaAlertFull", "quotaAlertRunOut", "quotaAlertBack", "monthlyBudget",
                    "hidden", "projectBudgets", "projectBudgetsSent", "providerBudgets", "providerBudgetsSent", "weekReport", "weekReportSent", "unusualAlert", "unusualSent",
                    "monthReport", "monthReportSent", "sessionAlert", "sessionAlertSent", "subscriptionPrice",
                    "longAlert", "longAlertSent", "cacheAlert", "cacheAlertSent", "parallelAlert", "parallelAlertSent", "renewDay", "renewSent",
                    "alertsPausedUntil", "popQuotas", "popSessions", "popSpend", "popWeek", "popAgents", "homeLayout"], d = UserDefaults.standard
        let old = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { d.set(v, forKey: k) } }
        body()
    }

    /// Costs a known amount: the price of a million input tokens times `millions`.
    func usage(_ provider: String, _ key: String, millions: Int = 1) -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-opus-4-1", project: (key as NSString).lastPathComponent,
                    day: Day.string(Date()), input: millions * 1_000_000, messages: 1, projectKey: key)
    }

    /// A refresh that found nothing new publishes nothing, so nothing is redrawn.
    @Test func sameScanPublishesNothing() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            let scan = Scan(records: [usage("claude", "/w/a"), usage("codex", "/w/b")],
                            hours: [HourBucket(provider: "claude", hour: 1, tokens: 1, cost: 1, projectKey: "/w/a")],
                            providers: [ProviderInfo(id: "claude", name: "C", symbol: "x", status: .active(records: 1), paths: [])])
            store.show(scan)
            var changes = 0
            let watch = store.objectWillChange.sink { _ in changes += 1 }
            store.show(scan)
            #expect(changes == 0)
            store.show(Scan(records: [usage("claude", "/w/a", millions: 2)], hours: scan.hours, providers: scan.providers))
            #expect(changes == 1 && store.records.first?.input == 2_000_000)
            watch.cancel()
        }
    }

    @Test func hiddenAgentsAndProjectsAreKeptButNotCounted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            store.post = { _, done in done(.sent) }
            store.monthlyBudget = 0
            let now = Date()
            func session(_ id: String, _ key: String, _ provider: String = "claude") -> SessionInfo {
                SessionInfo(id: id, projectKey: key, project: key, model: "m", start: now, last: now,
                            messages: 1, tokens: 1, cost: 1, active: 0, provider: provider)
            }
            let scan = Scan(records: [usage("claude", "/w/a"), usage("claude", "/w/b"), usage("codex", "/w/a")],
                            hours: [HourBucket(provider: "claude", hour: 1, tokens: 1, cost: 1, projectKey: "/w/a"),
                                    HourBucket(provider: "codex", hour: 1, tokens: 1, cost: 1, projectKey: "/w/b")],
                            providers: ["claude", "codex"].map {
                                ProviderInfo(id: $0, name: $0.uppercased(), symbol: "x", status: .active(records: 1), paths: [])
                            },
                            sessions: [session("1", "/w/a"), session("2", "/w/b"), session("3", "/w/b", "codex")])
            store.show(scan)
            let total = store.monthCost
            #expect(store.records.count == 3 && total > 0)

            store.hide(project: "/w/a", true)
            #expect(store.records.map(\.projectKey) == ["/w/b"])
            #expect(store.hours.map(\.projectKey) == ["/w/b"] && store.sessions.map(\.id) == ["2", "3"])
            #expect(abs(store.monthCost - total / 3) < 1e-9)  // no figure kept from before
            #expect(store.all.records.count == 3 && store.allProjects.count == 2)
            #expect(store.projectName("/w/a") == "a")

            store.hide(provider: "claude", true)
            #expect(store.records.isEmpty && store.sessions.map(\.id) == ["3"] && store.providers.map(\.id) == ["codex"])
            #expect(store.session == nil)  // the menu shows Claude Code's conversation only
            #expect(store.providerName("claude") == "CLAUDE" && store.all.providers.count == 2)
            #expect(Hidden.load() == Hidden(providers: ["claude"], projects: ["/w/a"]))

            // A new launch and a new scan hide the same things.
            let again = Store(disk: QuotaDisk(url: dir.appendingPathComponent("other.json")), start: false)
            again.show(scan)
            #expect(again.records.isEmpty)

            store.hide(project: "/w/a", false)
            store.hide(provider: "claude", false)
            #expect(store.records.count == 3 && Hidden.load().isEmpty)
        }
    }

    @Test func hidingAnAgentHidesItsQuotaWithoutAFalseAlert() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            store.monthlyBudget = 0
            store.quotaAlert = 0
            store.quotaAlertFull = true
            store.quotaAlertRunOut = false
            store.quotaAlertBack = true
            let provider = "test-" + UUID().uuidString
            func waiting() -> Bool {
                "\(UserDefaults.standard.object(forKey: "alertedQuotas") ?? "")".contains(provider + "|")
            }
            let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: 100,
                                resetsAt: Date().addingTimeInterval(7200), source: "live")
            store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-30))))
            let before = posted.count
            #expect(before == 1 && store.quotas.count == 1 && waiting())
            store.hide(provider: provider, true)
            #expect(store.quotas.isEmpty && posted.count == before && !waiting())
            store.hide(provider: provider, false)
            #expect(store.quotas.count == 1 && posted.count == before)
        }
    }

    func noon(_ day: String, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    func spend(_ day: String, _ key: String, _ millions: Int, provider: String = "claude") -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-opus-4-1", project: (key as NSString).lastPathComponent,
                    day: day, input: millions * 1_000_000, messages: 1, projectKey: key)
    }

    @Test func everyLiveSessionIsListedWhateverTheAgent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            let now = Date()
            func session(_ id: String, _ provider: String, ago: TimeInterval) -> SessionInfo {
                SessionInfo(id: id, projectKey: "/w/" + id, project: id, model: "m", start: now.addingTimeInterval(-3600),
                            last: now.addingTimeInterval(-ago), messages: 1, tokens: 1, cost: 1, active: 60, provider: provider)
            }
            store.show(Scan(sessions: [session("a", "claude", ago: 300), session("b", "codex", ago: 10),
                                       session("c", "gemini", ago: 120), session("d", "claude", ago: 3600)]))
            #expect(store.liveSessions.map(\.id) == ["b", "c", "a"])  // most recent first, the old one left out
            #expect(store.session?.id == "a")
        }
    }

    @Test func todayIsComparedWithAUsualDay() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-05-20")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            store.post = { _, _ in }
            let usual = (10...15).map { spend("2026-05-\($0)", "/w/a", 1) }
            let one = store.cost(usual[0])
            store.show(Scan(records: usual))
            #expect(store.usualDay(now: now) == nil)  // 6 days only
            store.show(Scan(records: usual + [spend("2026-05-16", "/w/a", 3)]))
            #expect(store.usualDay(now: now) == one)
            #expect(Store.timesUsual(2.1 * one, usual: one) == "2,1× d'habitude")
            #expect(Store.timesUsual(12 * one, usual: one) == "12× d'habitude")
            #expect(Store.timesUsual(0, usual: one) == nil)
            #expect(Store.timesUsual(one, usual: nil) == nil)
        }
    }

    @Test func hoursAndRecordsShareTheirProjectKeys() {
        func entry(_ key: String, _ project: String, _ dir: String?) -> Entry {
            Entry(key: key, ts: 1_780_000_000, model: "gpt-5", project: project, input: 10, output: 0,
                  cacheRead: 0, cacheWrite: 0, dir: dir)
        }
        let (records, hours) = Store.aggregate([(Codex(), ScanOutput(entries: [
            entry("1", "site", "/w/site"), entry("2", "site", nil), entry("3", "api", "/w/api"),
        ]))])
        #expect(Set(records.map(\.projectKey)) == ["/w/site", "/w/api"])
        #expect(Set(hours.map(\.projectKey)) == ["/w/site", "/w/api"])
        #expect(hours.reduce(0) { $0 + $1.tokens } == 30)
    }

    @Test func quittingSavesTheLastReadings() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("quota.json")
        let store = Store(disk: QuotaDisk(url: url), start: false)
        let now = Date().timeIntervalSince1970
        let a = QuotaSample(provider: "p", label: "5 h", t: now - 20, used: 10, resets: now + 3600, src: "live")
        var b = a
        b.t = now - 10
        b.used = 12
        store.merge([a])
        store.merge([b])  // less than 10 min after the first write: only saved on quit
        store.flushAndWait()
        #expect(Set(QuotaDisk(url: url).load()) == [a, b])
        let reopened = Store(disk: QuotaDisk(url: url), start: false)
        #expect(reopened.quotas.map(\.usedPercent) == [12])
    }
}
