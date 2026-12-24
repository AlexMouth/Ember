import Foundation
import Testing
@testable import Ember

@MainActor
struct NewAlertsTests {
    private func session(_ id: String = "a", context: Int? = 120_000, last: Date, hour: Bool? = nil, provider: String = "claude") -> SessionInfo {
        SessionInfo(id: id, projectKey: "p", project: "site", model: "claude-sonnet-4-5", start: last.addingTimeInterval(-600),
                    last: last, messages: 30, tokens: 1, cost: 1, active: 600, provider: provider, context: context, cacheHour: hour)
    }

    private let price = Price(input: 3, output: 15, cacheRead: 0.3, cacheWrite: 3.75)

    private func withStore(_ body: (Store) -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let keys = ["cacheAlert", "cacheAlertSent", "parallelAlert", "parallelAlertSent", "renewDay", "renewSent",
                    "subscriptionPrice", "alertsPausedUntil", "hidden"], d = UserDefaults.standard
        let old = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { d.set(v, forKey: k) } }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
        store.alertsPausedUntil = 0
        body(store)
    }

    // MARK: Alert log

    @Test func theLogKeepsTheNewestFirstAndStaysShort() {
        var list: [AlertLogEntry] = []
        for i in 0..<(AlertLog.keep + 5) {
            list = AlertLog.adding(AlertLogEntry(at: Date(timeIntervalSince1970: Double(i)), title: "Ember — t\(i)", body: "b"), to: list)
        }
        #expect(list.count == AlertLog.keep)
        #expect(list.first?.title == "Ember — t\(AlertLog.keep + 4)")
        #expect(AlertLog.shortTitle("Ember — cache expiré") == "cache expiré")
    }

    @Test func theLogIsSavedAndReadBack() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let disk = AlertLogDisk(url: url)
        #expect(disk.load().isEmpty)
        let e = AlertLogEntry(at: Date(timeIntervalSince1970: 1_000), title: "Ember — x", body: "y", page: "claude")
        disk.save([e])
        #expect(disk.load() == [e])
    }

    @Test func onlyAlertsMacOSShowedAreLogged() throws {
        try withStore { store in
            var answer = NoticeResult.sent
            store.post = { _, done in done(answer) }
            store.alert(Notice(title: "Ember — a", body: "1", id: "a")) {}
            answer = .refused
            store.alert(Notice(title: "Ember — b", body: "2", id: "b")) {}
            #expect(store.alertLog.map(\.title) == ["Ember — a"])
            #expect(store.alertLogDisk.load().count == 1)
            store.clearAlertLog()
            #expect(store.alertLog.isEmpty && store.alertLogDisk.load().isEmpty)
        }
    }

    @Test func aFailedSaveOfTheLogIsToldThenClearsItself() throws {
        try withStore { store in
            // A folder where the file should be: the write cannot work.
            let url = store.alertLogDisk.url
            try? FileManager.default.createDirectory(at: url.appendingPathComponent("x"), withIntermediateDirectories: true)
            store.logAlert(Notice(title: "Ember — a", body: "1", id: "a"))
            #expect(store.alertLogUnsaved)
            #expect(store.lookout([]).first?.id == "save-alerts")
            try? FileManager.default.removeItem(at: url)
            store.logAlert(Notice(title: "Ember — b", body: "2", id: "b"))
            #expect(!store.alertLogUnsaved)
            #expect(store.alertLogDisk.load().count == 2)  // the one that failed is not lost
        }
    }

    // MARK: Foldable sections

    @Test func openSectionsAreRemembered() throws {
        let name = "ember-test-" + UUID().uuidString
        let d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        #expect(AlertSection.load(d).isEmpty)
        AlertSection.save([.log, .quotas], d)
        #expect(AlertSection.load(d) == [.log, .quotas])
    }

    @Test func aFoldedSectionSaysWhatIsOn() {
        #expect(AlertSection.line(["sous 20 %", nil, "limite atteinte"], none: "Aucune") == "Sous 20 %, limite atteinte")
        #expect(AlertSection.line([nil, nil], none: "Aucune") == "Aucune")
    }

    // MARK: Curve

    @Test func longConversationsAreAveragedByGroups() {
        #expect(SessionCurve.points([0.1, 0.2]) == [0.1, 0.2])
        #expect(SessionCurve.points([]).isEmpty)
        let costs = (0..<400).map { Double($0) }
        let p = SessionCurve.points(costs)
        #expect(p.count == SessionCurve.maxPoints)
        #expect(p.first == 4.5 && p.last == 394.5)
    }

    @Test func sessionsKnowTheirCurveAndCacheLength() {
        let entries = (0..<3).map { i in
            Entry(key: "k\(i)", ts: Double(i * 60), model: "claude-sonnet-4-5", project: "p",
                  input: 10, output: 100, cacheRead: 1_000, cacheWrite: 500, session: "s", cacheWrite1h: i == 1 ? 500 : nil)
        }
        let s = SessionInfo.all(from: entries).first
        #expect(s?.curve?.count == 3)
        #expect(s?.cacheHour == true)
    }

    @Test func oldSavedSessionsLoadWithoutCurve() throws {
        let old = #"{"id":"a","projectKey":"p","project":"p","model":"m","start":0,"last":60,"messages":3,"tokens":9,"cost":1,"active":60,"provider":"claude"}"#
        let s = try JSONDecoder().decode(SessionInfo.self, from: Data(old.utf8))
        #expect(s.curve == nil && s.cacheHour == nil)
    }

    // MARK: Cache expiry

    @Test func theCacheAlertWaitsForTheExpiryAndForABigConversation() {
        let now = Date(timeIntervalSince1970: 100_000)
        #expect(CacheExpiry.due(session(last: now.addingTimeInterval(-200)), price: price, now: now) == nil)  // still warm
        let c = CacheExpiry.due(session(last: now.addingTimeInterval(-400)), price: price, now: now)
        #expect(c != nil)
        #expect(abs((c?.rewrite ?? 0) - 0.45) < 1e-9 && abs((c?.cached ?? 0) - 0.036) < 1e-9)
        #expect(CacheExpiry.due(session(last: now.addingTimeInterval(-400 - 3600)), price: price, now: now) == nil)  // long gone
        #expect(CacheExpiry.due(session(context: 20_000, last: now.addingTimeInterval(-400)), price: price, now: now) == nil)
        #expect(CacheExpiry.due(session(last: now.addingTimeInterval(-400), provider: "codex"), price: price, now: now) == nil)
        #expect(CacheExpiry.due(session(last: now.addingTimeInterval(-400), hour: true), price: price, now: now) == nil)  // one-hour cache
        #expect(CacheExpiry.due(session(last: now.addingTimeInterval(-4000), hour: true), price: price, now: now) != nil)
    }

    // MARK: Several at once

    @Test func theRateAddsUpEveryConversation() {
        let now = Date(timeIntervalSince1970: 10_000)
        let seen: [[SessionAlert.Seen]] = [
            [.init(at: now.addingTimeInterval(-900), cost: 1), .init(at: now.addingTimeInterval(-600), cost: 2), .init(at: now, cost: 5)],
            [.init(at: now.addingTimeInterval(-300), cost: 0), .init(at: now, cost: 1)],
        ]
        #expect(abs((ParallelRun.perMinute(seen, now: now) ?? 0) - 0.4) < 1e-9)  // $4 in 10 min
        #expect(ParallelRun.perMinute([[.init(at: now.addingTimeInterval(-60), cost: 0), .init(at: now, cost: 1)]], now: now) == nil)
    }

    @Test func manyLiveConversationsAlertOnceEveryTwoHours() throws {
        try withStore { store in
            var posted: [String] = []
            store.post = { n, done in posted.append(n.title); done(.sent) }
            let now = Date()
            store.sessions = (0..<3).map { session("s\($0)", last: now.addingTimeInterval(-30)) }
            for s in store.sessions {
                store.sessionSeen[s.id] = [.init(at: now.addingTimeInterval(-300), cost: 0), .init(at: now, cost: 1)]
            }
            store.parallelAlert = 3
            store.parallelAlertSent = 0
            store.checkParallel(now: now)
            store.checkParallel(now: now.addingTimeInterval(60))
            #expect(posted.count == 1)
            store.parallelAlert = 5
            store.parallelAlertSent = 0
            store.checkParallel(now: now)
            #expect(posted.count == 1)
        }
    }

    // MARK: Renewal

    @Test func renewalDatesFollowTheMonth() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Paris")!
        let d = { (y: Int, m: Int, day: Int) in cal.date(from: DateComponents(year: y, month: m, day: day))! }
        #expect(Renewal.next(day: 15, from: d(2026, 12, 13), cal: cal) == d(2026, 12, 15))
        #expect(Renewal.next(day: 13, from: d(2026, 12, 13), cal: cal) == d(2026, 12, 13))
        #expect(Renewal.next(day: 10, from: d(2026, 12, 13), cal: cal) == d(2027, 1, 10))
        #expect(Renewal.next(day: 31, from: d(2027, 2, 3), cal: cal) == d(2027, 2, 28))
        #expect(Renewal.previous(d(2027, 3, 31), day: 31, cal: cal) == d(2027, 2, 28))
        #expect(Renewal.next(day: 0, from: d(2026, 12, 13), cal: cal) == nil)
        #expect(Renewal.daysLeft(to: d(2026, 12, 15), from: d(2026, 12, 13).addingTimeInterval(3600 * 20), cal: cal) == 2)
    }

    @Test func theAdviceFollowsWhatTheSubscriptionIsWorth() {
        #expect(Renewal.advice(SubscriptionValue(price: 20, spent: 100)).contains(tr("au-dessus", "above")))
        #expect(Renewal.advice(SubscriptionValue(price: 100, spent: 150)) == tr("Garde-le, il est rentable.", "Keep it, it pays off."))
        #expect(Renewal.advice(SubscriptionValue(price: 100, spent: 70)).contains(tr("presque", "almost")))
        #expect(Renewal.advice(SubscriptionValue(price: 100, spent: 10)).contains(tr("moins cher", "cheaper")))
        #expect(Renewal.advice(SubscriptionValue(price: 20, spent: 2)).contains("API"))
        #expect(Renewal.percent(SubscriptionValue(price: 20, spent: 31)) == 155)
    }

    @Test func theRenewalReminderIsSentOnce() throws {
        try withStore { store in
            var posted: [Notice] = []
            store.post = { n, done in posted.append(n); done(.sent) }
            let now = Date()
            let soon = Calendar.current.date(byAdding: .day, value: 2, to: now)!
            store.subscriptionPrice = 20
            store.renewDay = 0
            store.renewSent = ""
            store.checkRenewal(now: now)
            #expect(posted.isEmpty)
            store.renewDay = Calendar.current.component(.day, from: soon)
            guard store.renewalValue(now: now)?.days == 2 else { return }  // a month end clamps the day: nothing to check
            store.checkRenewal(now: now)
            store.checkRenewal(now: now)
            #expect(posted.count == 1)
            #expect(posted.first?.id.hasPrefix("renew ") == true)
        }
    }
}
