import Combine
import Foundation
import Testing

@testable import Ember

extension StoreTests {
    @Test func aLiveReadingAlertsAtOnceAndOnlyOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [String] = []
            store.post = { notice, done in posted.append(notice.body); done(.sent) }
            store.quotaAlert = 20
            store.quotaAlertFull = true
            store.quotaAlertRunOut = false
            store.quotaAlertBack = false
            let provider = "test-" + UUID().uuidString
            // Just before a minute boundary, then just after it.
            let reset = (Date().timeIntervalSince1970 / 60).rounded(.up) * 60 + 7200
            @MainActor func read(_ used: Double, reset: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used,
                                    resetsAt: Date(timeIntervalSince1970: reset), source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(50, reset: reset, ago: 40)
            #expect(posted.isEmpty)
            read(85, reset: reset - 1, ago: 30)
            #expect(posted.count == 1 && posted.first?.hasPrefix("Il reste 15 % de quota.") == true)
            read(85, reset: reset - 1, ago: 30)  // the same reading again
            read(86, reset: reset + 1, ago: 20)
            store.apply(.failure(LiveError(message: "échec")))
            #expect(posted.count == 1)
            read(100, reset: reset, ago: 10)
            #expect(posted.count == 2 && posted.last?.hasPrefix("Limite atteinte.") == true)
        }
    }

    @Test func anAlertMacOSRefusedIsSentLater() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answers: [@MainActor (NoticeResult) -> Void] = []
            store.post = { notice, done in posted.append(notice); answers.append(done) }
            store.quotaAlert = 20
            store.quotaAlertFull = false
            store.quotaAlertRunOut = false
            store.quotaAlertBack = false
            let provider = "test-" + UUID().uuidString
            let reset = Date().addingTimeInterval(7200)
            @MainActor func read(_ used: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used, resetsAt: reset, source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(85, ago: 50)
            read(86, ago: 40)  // macOS has not answered yet
            #expect(posted.count == 1 && posted.first?.page == provider)
            answers[0](.refused)
            #expect(store.noticeProblem != nil)
            read(87, ago: 30)
            #expect(posted.count == 2 && posted.last?.id == posted.first?.id)
            answers[1](.sent)
            #expect(store.noticeProblem == nil)
            read(88, ago: 20)
            #expect(posted.count == 2)
        }
    }

    @Test func aQuotaBackIsToldUntilMacOSTakesIt() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.quotaAlert = 0
            store.quotaAlertFull = false
            store.quotaAlertRunOut = false
            store.quotaAlertBack = true
            let provider = "test-" + UUID().uuidString
            let reset = Date().addingTimeInterval(7200)
            @MainActor func read(_ used: Double, ago: Double) {
                let w = QuotaWindow(provider: provider, label: "5 h", usedPercent: used, resetsAt: reset, source: "live")
                store.apply(.success(LiveReading(windows: [w], at: Date().addingTimeInterval(-ago))))
            }
            read(100, ago: 50)
            #expect(posted.isEmpty)
            read(0, ago: 40)
            #expect(posted.count == 1 && posted.first?.page == provider)
            #expect(posted.first?.body == "Le quota est de nouveau disponible.")
            answer = .sent
            read(1, ago: 30)
            #expect(posted.count == 2)
            read(2, ago: 20)
            #expect(posted.count == 2)
        }
    }

    @Test func theUsualDayIsTheMedianOfDaysWithSpend() {
        var daily: [String: Double] = [:]
        for d in 1...6 { daily[String(format: "2026-05-%02d", d)] = Double(d) }
        daily["2026-05-07"] = 0  // a day without use does not count
        daily["2026-05-20"] = 500  // today and after are left out
        #expect(UnusualDay.usual(daily: daily, today: "2026-05-20") == nil)  // only 6 days
        daily["2026-05-08"] = 100  // an exceptional day barely moves the median
        #expect(UnusualDay.usual(daily: daily, today: "2026-05-20") == 4)
        daily["2026-05-09"] = 7
        #expect(UnusualDay.usual(daily: daily, today: "2026-05-20") == 4.5)
        #expect(UnusualDay.isUnusual(today: 30, usual: 10))
        #expect(!UnusualDay.isUnusual(today: 29, usual: 10))
        #expect(!UnusualDay.isUnusual(today: 9, usual: 1))  // too small to bother
    }

    @Test func anUnusualDayIsToldOnceADay() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-05-20"), next = try noon("2026-05-21")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            let usual = (10...16).map { spend("2026-05-\($0)", "/w/a", 1) }
            let one = store.cost(usual[0])
            store.show(Scan(records: usual + [spend("2026-05-20", "/w/b", 2), spend("2026-05-20", "/w/a", 1)]))
            #expect(store.unusualNotice(now: now)?.notice.body.hasPrefix("Aujourd'hui : \(money(3 * one)), soit 3 fois") == true)
            store.show(Scan(records: usual + [spend("2026-05-20", "/w/b", 2)]))
            #expect(store.unusualNotice(now: now) == nil)  // twice a usual day
            let loop = usual + [spend("2026-05-20", "/w/b", 3), spend("2026-05-20", "", 2)]
            store.show(Scan(records: loop))
            #expect(store.unusualNotice(now: now)?.notice.body
                    == "Aujourd'hui : \(money(5 * one)), soit 5 fois une journée habituelle (\(money(one))).\nProjet principal : b, \(money(3 * one)).\nUne IA tourne peut-être en boucle.")
            #expect(store.unusualNotice(now: now)?.day == "2026-05-20")

            store.unusualSent = ""
            store.unusualAlert = false
            store.checkUnusual(now: now)
            #expect(posted.isEmpty)
            store.unusualAlert = true
            store.checkUnusual(now: now)
            #expect(posted.count == 1 && store.unusualSent == "")  // refused: tried again
            answer = .sent
            store.checkUnusual(now: now)
            store.checkUnusual(now: now)
            #expect(posted.count == 2 && store.unusualSent == "2026-05-20")
            store.show(Scan(records: loop + [spend("2026-05-21", "/w/b", 9)]))
            store.checkUnusual(now: next)
            #expect(posted.count == 3 && store.unusualSent == "2026-05-21")
            #expect(posted[0].id == posted[1].id && posted[1].id != posted[2].id)

            // Hidden projects are left out.
            store.hide(project: "/w/b", true)
            #expect(store.unusualNotice(now: next) == nil)
        }
    }

    @Test func aCostlyConversationIsToldOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            store.sessionAlertSent = ""
            store.sessionAlert = 20
            @MainActor func session(_ id: String, start: TimeInterval, cost: Double, last: TimeInterval = 0) -> SessionInfo {
                SessionInfo(id: id, projectKey: "/w/" + id, project: id, model: "m", start: now.addingTimeInterval(-start),
                            last: now.addingTimeInterval(-last), messages: 1, tokens: 1, cost: cost, active: 60)
            }
            // Young and dear: told. Young and cheap, or dear but over: not told.
            store.sessions = [session("loop", start: 1800, cost: 25), session("calm", start: 1800, cost: 5),
                              session("done", start: 1800, cost: 90, last: 1200)]
            store.checkSessions(now: now)
            #expect(posted.map(\.id) == ["session loop"])
            #expect(posted.first?.body.contains("dans la dernière heure") == true)
            store.checkSessions(now: now)
            #expect(posted.count == 1)  // once per conversation

            // An old one counts only what it spent since Ember first saw it in the hour.
            store.sessions = [session("old", start: 7200, cost: 100)]
            store.checkSessions(now: now)
            #expect(posted.count == 1)
            store.sessions = [session("old", start: 7200, cost: 115, last: -600)]
            store.checkSessions(now: now.addingTimeInterval(600))
            #expect(posted.count == 1)
            store.sessions = [session("old", start: 7200, cost: 121, last: -1200)]
            store.checkSessions(now: now.addingTimeInterval(1200))
            #expect(posted.map(\.id) == ["session loop", "session old"])
            #expect(store.sessionAlertSent == "loop\nold")

            // Off: nothing.
            store.sessionAlert = 0
            store.sessions = [session("new", start: 60, cost: 500)]
            store.checkSessions(now: now)
            #expect(posted.count == 2)
        }
    }

    @Test func aPauseEndsAtTheRightTime() throws {
        let now = try noon("2026-12-03", 22, 30)
        #expect(AlertPause.hour.end(now: now) == now.addingTimeInterval(3600))
        #expect(AlertPause.threeHours.end(now: now) == now.addingTimeInterval(3 * 3600))
        #expect(AlertPause.tomorrow.end(now: now) == (try noon("2026-12-04", 8)))
        #expect(AlertPause.tomorrow.end(now: try noon("2026-12-04", 1)) == (try noon("2026-12-05", 8)))
        #expect(AlertPause.waits("week 2026-11-30") && AlertPause.waits("month 2026-11") && !AlertPause.waits("budget x"))
    }

    @Test func aPauseDropsAlertsButKeepsSummaries() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [String] = []
            store.post = { notice, done in posted.append(notice.id); done(.sent) }
            store.pauseAlerts(.hour)
            #expect(store.pausedUntil() != nil && !store.pauseText.isEmpty)
            var dropped = false, summary = false
            store.alert(Notice(title: "t", body: "b", id: "budget a")) { dropped = true }
            store.alert(Notice(title: "t", body: "b", id: "week 2026-11-30")) { summary = true }
            #expect(posted.isEmpty && dropped && !summary)
            store.pauseAlerts(nil)
            #expect(store.pausedUntil() == nil)
            store.alert(Notice(title: "t", body: "b", id: "week 2026-11-30")) { summary = true }
            #expect(posted == ["week 2026-11-30"] && summary)
        }
    }
}
