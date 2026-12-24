import Combine
import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

@Suite struct QuotaTests {
    private func info(used: Double, hoursElapsed: Double, window: String = "5 h") -> QuotaInfo {
        let mins = Double(QuotaMath.minutes(window))
        let reset = Date().addingTimeInterval(mins * 60 - hoursElapsed * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: window, usedPercent: used, resetsAt: reset, source: "live"), samples: [])
    }

    @Test func labelMinutes() {
        #expect(QuotaMath.minutes("5 h") == 300)
        #expect(QuotaMath.minutes("7 j") == 10_080)
        #expect(QuotaMath.label(minutes: 300) == "5 h")
    }

    @Test func evenBurnIsOnPace() {
        let i = info(used: 50, hoursElapsed: 2.5)
        #expect(abs(i.ahead) < 1)
        #expect(!i.willRunOut)
    }

    @Test func fastBurnRunsOut() {
        let i = info(used: 80, hoursElapsed: 2)
        #expect(i.willRunOut)
        #expect((i.projected ?? 0) < 0)
    }

    // MARK: 5 h session estimate

    /// Three past sessions at $0.20 per point, the last one resetting at t = 600 000.
    private var pastSamples: [QuotaSample] {
        [200_400.0, 400_200, 600_000].map {
            QuotaSample(provider: "claude", label: "5 h", t: $0 - 60, used: 10, resets: $0, src: "live")
        }
    }
    private let pastCosts: [(ts: Double, cost: Double)] = [200_400.0, 400_200, 600_000].map { ($0 - 3_600, 2) }

    @Test func noMessageSinceResetMeansNoOpenSession() {
        let e = SessionEstimate.make(samples: pastSamples, costs: pastCosts, now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func openSessionIsEstimatedFromSpend() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 609_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 610_000))
        #expect(abs((e.used ?? -1) - 20) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 604_800 + 18_000))  // first message rounded down to 10 min
    }

    @Test func messageAfterTheSessionEndsOpensANewOne() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3), (ts: 623_000, cost: 1)]
        let e = try #require(SessionEstimate.make(samples: pastSamples, costs: costs, now: 624_000))
        #expect(abs((e.used ?? -1) - 5) < 1e-6)
        #expect(e.resetsAt == Date(timeIntervalSince1970: 622_800 + 18_000))
        // Past its own end, that session is closed too.
        #expect(SessionEstimate.make(samples: pastSamples, costs: costs, now: 650_000)?.resetsAt == nil)
    }

    @Test func weeklyOnlyReadingMeansNoSessionWasOpen() {
        let weekly = QuotaSample(provider: "claude", label: "7 j", t: 606_000, used: 22, resets: 900_000, src: "live")
        let e = SessionEstimate.make(samples: pastSamples + [weekly], costs: pastCosts + [(ts: 605_000, cost: 3)], now: 610_000)
        #expect(e == SessionEstimate(used: 0, resetsAt: nil))
    }

    @Test func estimateNeedsEnoughHistory() throws {
        let costs = pastCosts + [(ts: 605_000, cost: 3)]
        let e = try #require(SessionEstimate.make(samples: Array(pastSamples.suffix(1)), costs: costs, now: 610_000))
        #expect(e.used == nil && e.resetsAt != nil)
        #expect(SessionEstimate.make(samples: [], costs: costs, now: 610_000) == nil)
    }

    // MARK: stale readings

    private func weekly(readings: [(age: Double, src: String)], source: String = "live") -> QuotaInfo {
        let now = Date().timeIntervalSince1970, reset = now + 3 * 86_400
        let s = readings.map { QuotaSample(provider: "claude", label: "7 j", t: now - $0.age, used: 22, resets: reset, src: $0.src) }
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: "7 j", usedPercent: 22,
                                        resetsAt: Date(timeIntervalSince1970: reset), source: source), samples: s)
    }

    @Test func recentReadingIsNotStale() {
        let i = weekly(readings: [(600, "live")])
        #expect(!i.isStale && i.projected != nil)
        #expect(i.series.last?.0 == i.now)
    }

    @Test func aPointIsAddedOnlyWhereTheSeriesCrossesThePace() {
        let now = Date().timeIntervalSince1970
        func info(_ readings: [(hoursAgo: Double, used: Double)]) -> QuotaInfo {
            QuotaInfo(q: QuotaWindow(provider: "test", label: "5 h", usedPercent: readings.last!.used,
                                     resetsAt: Date(timeIntervalSince1970: now + 3600), source: "live"),
                      samples: readings.map { QuotaSample(provider: "test", label: "5 h", t: now - $0.hoursAgo * 3600, used: $0.used,
                                                          resets: now + 3600, src: "live") })
        }
        // Four hours in: more used than the even pace at one hour (20 %), less at four (80 %).
        let crossing = info([(3, 40), (0.01, 60)])
        let added = crossing.seriesAndCrossings.filter { p in !crossing.series.contains { $0.0 == p.0 } }
        #expect(added.count == 1)
        if let p = added.first {
            #expect(abs(p.1 - crossing.pace(at: p.0)) < 0.001)
            #expect(p.0.timeIntervalSince1970 > now - 3 * 3600 && p.0.timeIntervalSince1970 < now)
        }
        let ahead = info([(3, 40), (0.01, 90)])
        #expect(ahead.seriesAndCrossings.count == ahead.series.count)
    }

    @Test func oldReadingHasNoProjectionNorFlatTail() {
        let i = weekly(readings: [(90_000, "live"), (86_400, "live")])
        #expect(i.isStale && i.projected == nil && !i.willRunOut)
        #expect(i.series.last?.0 == i.readAt)
        #expect(i.remaining == 78)
    }

    @Test func reconstructedPointsAreNotReadings() {
        #expect(weekly(readings: [(86_400, "live"), (60, "reconstitué")]).isStale)
        #expect(weekly(readings: [(60, "reconstitué")]).readAt == nil)
    }

    @Test func localLogsNeverGoStale() {
        let i = weekly(readings: [(86_400, "journal local")], source: "journal local")
        #expect(!i.isStale && i.projected != nil)
    }

    @Test func slowBurnIsAhead() {
        #expect(info(used: 10, hoursElapsed: 3).ahead > 0)
    }
}

@Suite struct QuotaAlertTests {
    /// On a minute boundary: one second earlier is another minute.
    private let reset = 1_000_020.0
    private var now: Date { Date(timeIntervalSince1970: reset - 3600) }

    private func window(_ used: Double, reset: Double? = nil, label: String = "5 h", provider: String = "claude") -> QuotaWindow {
        QuotaWindow(provider: provider, label: label, usedPercent: used,
                    resetsAt: Date(timeIntervalSince1970: reset ?? self.reset), source: "live")
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], threshold: Int = 20, full: Bool = true,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        due(quotas, sent: sent, .init(threshold: threshold, full: full), now: now)
    }

    private func due(_ quotas: [QuotaWindow], sent: [String] = [], _ wanted: QuotaAlert.Wanted,
                     now: Date? = nil) -> (alerts: [QuotaAlert], sent: [String]) {
        let now = now ?? self.now
        return QuotaAlert.due(quotas.map { QuotaInfo(q: $0, samples: [], now: now) }, sent: sent, wanted: wanted, now: now)
    }

    @Test func aQuotaIsBackAfterItsLimitOnly() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        #expect(due([window(99)], back).sent.isEmpty)
        let blocked = due([window(100)], back)
        #expect(blocked.alerts.isEmpty && blocked.sent == ["claude|5 h@16667?"])
        // Still blocked, a moving reset time, rounding, or a reading missing before the reset.
        for q in [[window(100)], [window(100, reset: reset + 61)], [window(98)], []] {
            let r = due(q, sent: blocked.sent, back)
            #expect(r.alerts.isEmpty && r.sent == blocked.sent)
        }
        // At the reset, with or without a new window, or earlier if the provider gives it back.
        for (q, t) in [([], later), ([window(3, reset: reset + 18_000)], later), ([window(0)], now)] {
            let r = due(q, sent: blocked.sent, back, now: t)
            #expect(r.alerts.map(\.kind) == [.back] && r.alerts.first?.q.provider == "claude" && r.alerts.first?.q.label == "5 h")
            #expect(r.sent == blocked.sent)  // until macOS takes it
        }
        // Much later than the reset, but still within the delay.
        #expect(due([], sent: blocked.sent, back, now: later.addingTimeInterval(QuotaAlert.backFor - 60)).alerts.count == 1)
        for (wanted, t) in [(back, later.addingTimeInterval(QuotaAlert.backFor)), (QuotaAlert.Wanted(full: true), now)] {
            let r = due([], sent: blocked.sent, wanted, now: t)
            #expect(r.alerts.isEmpty && r.sent.isEmpty)
        }
    }

    @Test func aQuotaIsNotBackWhileAnotherWindowBlocks() {
        let back = QuotaAlert.Wanted(back: true)
        let later = Date(timeIntervalSince1970: reset + 1)
        let week = window(100, reset: reset + 86_400, label: "7 j")
        let sent = due([window(100), week, window(100, provider: "codex")], back).sent
        #expect(sent.count == 3)
        let r = due([week], sent: sent, back, now: later)
        #expect(r.alerts.map(\.q.provider) == ["codex"])
        #expect(r.sent == ["claude|7 j@18107?", "codex|5 h@16667?"])
        // Both end together: one notification.
        let both = due([window(100), window(100, label: "7 j")], back).sent
        let one = due([], sent: both, back, now: later)
        #expect(one.alerts.count == 1 && one.sent.count == 1)
    }

    @Test func runningOutIsToldOncePerWindow() {
        let wanted = QuotaAlert.Wanted(runOut: true)
        // 2 h into a 5 h window: 60 % used lasts 3 h 20 min.
        let t = Date(timeIntervalSince1970: reset - 3 * 3600)
        let r = due([window(60)], wanted, now: t)
        #expect(r.alerts.map(\.kind) == [.runOut] && r.sent == ["claude5 h@16667~"])
        #expect(abs(r.alerts[0].runsOutAt!.timeIntervalSince1970 - (reset - 6000)) < 1)
        #expect(due([window(70, reset: reset + 1)], sent: r.sent, wanted, now: t).alerts.isEmpty)
        #expect(due([window(39)], wanted, now: t).alerts.isEmpty)
        #expect(due([window(60)], wanted, now: Date(timeIntervalSince1970: reset - 4.5 * 3600)).alerts.isEmpty)  // too early
        #expect(due([window(60)], .init(threshold: 20, full: true, back: true), now: t).alerts.isEmpty)  // off
        #expect(due([window(100)], wanted, now: t).alerts.isEmpty)
        // The low alert says it all.
        #expect(due([window(85)], .init(threshold: 20, runOut: true), now: t).alerts.map(\.kind) == [.low])
        let stale = QuotaInfo(q: window(60), samples: [QuotaSample(provider: "claude", label: "5 h", t: t.timeIntervalSince1970 - 3600,
                                                                   used: 60, resets: reset, src: "live")], now: t)
        #expect(QuotaAlert.due([stale], sent: [], wanted: wanted, now: t).alerts.isEmpty)
    }

    @Test func theBudgetForecastNeedsAFewDaysAndABudgetLeft() {
        #expect(Store.willExceed(100, spent: 30, projection: 150, day: 5))
        #expect(!Store.willExceed(100, spent: 30, projection: 150, day: 4))
        #expect(!Store.willExceed(100, spent: 30, projection: 100, day: 20))
        #expect(!Store.willExceed(100, spent: 100, projection: 150, day: 20))
    }

    @Test func aMovingResetTimeDoesNotAlertTwice() {
        let first = due([window(85)])
        #expect(first.alerts.map(\.id) == ["claude5 h@16667"])
        for moved in [reset - 1, reset + 1.5, reset + 61, reset - 61] {
            let again = due([window(86, reset: moved)], sent: first.sent)
            #expect(again.alerts.isEmpty && again.sent == first.sent)
        }
        // Keys saved by earlier versions have the same format.
        #expect(due([window(85)], sent: ["claude5 h@16666"]).alerts.isEmpty)
    }

    @Test func aNewWindowAlertsAgain() {
        let sent = due([window(85)]).sent
        let next = due([window(85, reset: reset + 5 * 3600)], sent: sent, now: Date(timeIntervalSince1970: reset + 60))
        #expect(next.alerts.count == 1)
    }

    @Test func thresholdAndLimitAlertOnceEach() {
        let low = due([window(85)])
        let full = due([window(100)], sent: low.sent)
        #expect(full.alerts.map(\.kind) == [.full] && full.alerts.first?.id.hasSuffix("!") == true)
        #expect(due([window(100, reset: reset - 1)], sent: full.sent).alerts.isEmpty)
        #expect(due([window(79)]).alerts.isEmpty)
        #expect(due([window(80)]).alerts.count == 1)
    }

    @Test func windowsAndProvidersAreSeparate() {
        let all = [window(85), window(85, label: "7 j"), window(85, provider: "codex")]
        let first = due(all)
        #expect(first.alerts.count == 3)
        #expect(due(all, sent: first.sent).alerts.isEmpty)
        #expect(due(all, sent: due([window(85)]).sent).alerts.map(\.q) == Array(all.dropFirst()))
    }

    @Test func switchedOffAlertsAreNotRemembered() {
        let off = due([window(85)], threshold: 0)
        #expect(off.alerts.isEmpty && off.sent.isEmpty)
        #expect(due([window(100)], full: false).alerts.isEmpty)
        #expect(due([window(100)], threshold: 0).alerts.count == 1)
    }

    @Test func endedOrUndatedWindowsDoNotAlert() {
        var undated = window(85)
        undated.resetsAt = nil
        #expect(due([window(85, reset: now.timeIntervalSince1970), undated]).alerts.isEmpty)
    }

    @Test func aWeeklyAlertOutlivesManySessions() {
        let week = window(85, reset: reset + 7 * 86_400, label: "7 j")
        var sent: [String] = [], weekly = 0, sessions = 0
        // 33 sessions with two alerts each: more than the 40 entries kept before.
        for n in 0..<33 {
            let end = reset + Double(n) * 5 * 3600, t = Date(timeIntervalSince1970: end - 600)
            for used in [85.0, 100] {
                let r = due([window(used, reset: end), week], sent: sent, now: t)
                sent = r.sent
                weekly += r.alerts.filter { $0.q.label == "7 j" }.count
                sessions += r.alerts.filter { $0.q.label == "5 h" }.count
            }
        }
        #expect(weekly == 1 && sessions == 66)
        #expect(sent.count == 3)  // the weekly one and the two of the current session
    }

    @Test func oldAndUnreadableEntriesAreDropped() {
        #expect(due([], sent: ["claude5 h@1", "n'importe quoi", "claude5 h@16667!"]).sent == ["claude5 h@16667!"])
    }
}

@Suite(.serialized) @MainActor struct QuotaStoreTests {
    private func sample(_ n: Int) -> QuotaSample {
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

    private struct Refused: Error {}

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
    private func keepingPreferences(_ body: () -> Void) {
        let keys = ["alertedQuotas", "quotaAlert", "quotaAlertFull", "quotaAlertRunOut", "quotaAlertBack", "monthlyBudget",
                    "hidden", "projectBudgets", "projectBudgetsSent", "providerBudgets", "providerBudgetsSent", "weekReport", "weekReportSent", "unusualAlert", "unusualSent",
                    "monthReport", "monthReportSent", "sessionAlert", "sessionAlertSent", "subscriptionPrice",
                    "longAlert", "longAlertSent", "cacheAlert", "cacheAlertSent", "parallelAlert", "parallelAlertSent", "renewDay", "renewSent",
                    "alertsPausedUntil", "popQuotas", "popSessions", "popSpend", "popWeek", "popAgents", "homeLayout"], d = UserDefaults.standard
        let old = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, old) { d.set(v, forKey: k) } }
        body()
    }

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

    /// Costs a known amount: the price of a million input tokens times `millions`.
    private func usage(_ provider: String, _ key: String, millions: Int = 1) -> UsageRecord {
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

    private func noon(_ day: String, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        let start = try #require(Day.date(day))
        return try #require(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: start))
    }

    @Test func theWeekReportCoversTheLastFullWeek() throws {
        func week(_ day: String, _ hour: Int = 12, _ minute: Int = 0) throws -> [String]? {
            WeekReport.week(now: try noon(day, hour, minute)).map { [Day.string($0.from), Day.string($0.to)] }
        }
        // 2026-05-18 is a Monday.
        #expect(try week("2026-05-18", 7, 59) == nil)
        #expect(try week("2026-05-18", 8) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-19", 1) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-24", 23) == ["2026-05-11", "2026-05-17"])
        #expect(try week("2026-05-25", 9) == ["2026-05-18", "2026-05-24"])
        // Over a new year, and over the changes of time in America and in Europe.
        #expect(try week("2027-01-04") == ["2026-12-28", "2027-01-03"])
        #expect(try week("2026-03-09") == ["2026-03-02", "2026-03-08"])
        #expect(try week("2026-03-30") == ["2026-03-23", "2026-03-29"])
        #expect(try week("2026-10-26") == ["2026-10-19", "2026-10-25"])
        #expect(try week("2026-11-02") == ["2026-10-26", "2026-11-01"])
    }

    private func spend(_ day: String, _ key: String, _ millions: Int, provider: String = "claude") -> UsageRecord {
        UsageRecord(provider: provider, model: "claude-opus-4-1", project: (key as NSString).lastPathComponent,
                    day: day, input: millions * 1_000_000, messages: 1, projectKey: key)
    }

    @Test func theWeekReportSaysWhatWasSpent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-05-20")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            store.post = { _, _ in }
            @MainActor func body(_ rs: [UsageRecord]) -> String? {
                store.show(Scan(records: rs))
                return store.weekNotice(now: now)?.notice.body
            }
            let one = store.cost(spend("2026-05-11", "/w/a", 1))
            let old = spend("2026-05-01", "/w/a", 1), before = spend("2026-05-10", "/w/b", 2)
            let both = [spend("2026-05-11", "/w/a", 1), spend("2026-05-17", "/w/b", 3)]
            let outside = spend("2026-05-18", "/w/c", 50)

            #expect(body([]) == nil)
            #expect(body([old, before, outside]) == nil)  // nothing that week
            let start = "Du 11/05 au 17/05 : \(money(4 * one))"
            let top = "\nProjet principal : b, \(money(3 * one)) (75 %)."
            #expect(body([old, before, outside] + both) == start + ", +100 % par rapport aux 7 jours précédents." + top)
            #expect(body([old] + both) == start + ", rien les 7 jours précédents." + top)
            #expect(body(both) == start + ", historique trop court pour comparer." + top)
            #expect(store.weekNotice(now: now)?.monday == "2026-05-11")
            #expect(store.weekNotice(now: now)?.notice.page == "overview")

            // Usage without a project counts, but is never the main project.
            let none = spend("2026-05-12", "", 4)
            #expect(body([old, before, none] + both)?.hasSuffix("\nProjet principal : b, \(money(3 * one)) (38 %).") == true)
            #expect(body([old, before, none]) == start + ", +100 % par rapport aux 7 jours précédents.")

            // Hidden projects and agents are left out, of the comparison too.
            _ = body([old, before] + both)
            store.hide(project: "/w/b", true)
            #expect(store.weekNotice(now: now)?.notice.body
                    == "Du 11/05 au 17/05 : \(money(one)), rien les 7 jours précédents.\nProjet principal : a, \(money(one)) (100 %).")
            store.hide(provider: "claude", true)
            #expect(store.weekNotice(now: now) == nil)
        }
    }

    @Test func theWeekReportIsSentOnceAWeek() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let early = try noon("2026-05-18", 7), monday = try noon("2026-05-18", 8)
        let sunday = try noon("2026-05-24"), next = try noon("2026-05-25")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.show(Scan(records: [spend("2026-05-12", "/w/a", 1), spend("2026-05-20", "/w/a", 1)]))
            store.weekReportSent = ""
            store.weekReport = false
            store.checkWeek(now: monday)
            store.weekReport = true
            store.checkWeek(now: early)
            #expect(posted.isEmpty)

            store.checkWeek(now: monday)
            #expect(posted.count == 1 && store.weekReportSent == "")  // refused: tried again
            answer = .sent
            store.checkWeek(now: monday)
            store.checkWeek(now: sunday)
            #expect(posted.count == 2 && store.weekReportSent == "2026-05-11")
            store.checkWeek(now: next)
            store.checkWeek(now: next)
            #expect(posted.count == 3 && store.weekReportSent == "2026-05-18")
            #expect(posted[0].id == posted[1].id && posted[1].id != posted[2].id)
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

    @Test func projectBudgetsAlertOncePerLevelWithoutAGeneralBudget() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            for k in [Hidden.key, ProjectBudgetDisk.budgets, ProjectBudgetDisk.sent] { UserDefaults.standard.removeObject(forKey: k) }
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            var answer = NoticeResult.refused
            store.post = { notice, done in posted.append(notice); done(answer) }
            store.monthlyBudget = 0
            let key = "/w/a, b|c"
            store.show(Scan(records: [usage("claude", key), usage("claude", "/w/other", millions: 50)]))
            let spent = store.cost(store.records[0])

            store.setBudget(0, project: key)
            #expect(store.budgetsFollowed.isEmpty && posted.isEmpty && store.projectBudgets[key] == 0)

            store.setBudget(spent / 0.9, project: key)
            #expect(posted.count == 1 && ProjectBudgetDisk.loadSent().isEmpty)  // refused: tried again
            answer = .sent
            store.checkProjectBudgets()
            store.checkProjectBudgets()
            #expect(posted.count == 2 && posted.last?.title.contains("80 %") == true)

            store.setBudget(spent, project: key)
            store.checkProjectBudgets()
            #expect(posted.count == 3 && posted.last?.title.contains("100 %") == true)
            #expect(ProjectBudgetDisk.load() == [key: spent] && ProjectBudgetDisk.loadSent().keys.sorted() == [key])

            // Hidden: kept, not followed. Without any usage left, it can still be found and removed.
            UserDefaults.standard.removeObject(forKey: ProjectBudgetDisk.sent)
            store.hide(project: key, true)
            #expect(store.budgetsFollowed.isEmpty && posted.count == 3 && store.projectBudgets[key] == spent)
            store.show(Scan())
            #expect(store.allProjects.map(\.key) == [key])
            store.setBudget(nil, project: key)
            store.hide(project: key, false)
            #expect(store.allProjects.isEmpty && ProjectBudgetDisk.load().isEmpty)
        }
    }

    @Test func providerBudgetsAlertOncePerLevelAndSkipHiddenAIs() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        keepingPreferences {
            for k in [Hidden.key, ProviderBudgetDisk.budgets, ProviderBudgetDisk.sent] { UserDefaults.standard.removeObject(forKey: k) }
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            store.monthlyBudget = 0
            store.show(Scan(records: [usage("claude", "/w/a"), usage("codex", "/w/b", millions: 50)],
                            providers: [ProviderInfo(id: "claude", name: "Claude", symbol: "sparkle", status: .active(records: 1), paths: []),
                                        ProviderInfo(id: "codex", name: "Codex", symbol: "terminal", status: .active(records: 1), paths: [])]))
            let spent = store.cost(store.records.first { $0.provider == "claude" }!)

            store.setBudget(0, provider: "claude")
            #expect(store.providerBudgetsFollowed.isEmpty && posted.isEmpty && store.providerBudgets["claude"] == 0)

            store.setBudget(spent / 0.9, provider: "claude")
            store.checkProviderBudgets()
            #expect(posted.count == 1 && posted.last?.title.contains("Claude") == true && posted.last?.title.contains("80 %") == true)
            // Only Claude's spend counts, not Codex's.
            #expect(abs(store.providerBudgetsFollowed[0].spent - spent) < 0.0001)

            store.setBudget(spent, provider: "claude")
            #expect(posted.count == 2 && posted.last?.title.contains("100 %") == true)
            #expect(ProviderBudgetDisk.load() == ["claude": spent] && ProviderBudgetDisk.loadSent().keys.sorted() == ["claude"])

            // Hidden: kept, not followed.
            UserDefaults.standard.removeObject(forKey: ProviderBudgetDisk.sent)
            store.hide(provider: "claude", true)
            #expect(store.providerBudgetsFollowed.isEmpty && posted.count == 2)
            store.hide(provider: "claude", false)
            store.setBudget(nil, provider: "claude")
            #expect(ProviderBudgetDisk.load().isEmpty)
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

    @Test func csvExportReportsAWriteError() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
        let url = dir.appendingPathComponent("export.csv")
        try store.writeCSV([], to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("day,provider,model"))
        #expect(throws: (any Error).self) { try store.writeCSV([], to: dir.appendingPathComponent("absent/export.csv")) }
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

    // MARK: monthly summary, costly conversation, subscription, model advice

    @Test func theMonthReportCoversTheLastFullMonth() throws {
        func month(_ day: String, _ hour: Int = 12) throws -> [String]? {
            MonthReport.month(now: try noon(day, hour)).map { [Day.string($0.from), Day.string($0.to)] }
        }
        #expect(try month("2026-12-01", 7) == nil)
        #expect(try month("2026-12-01", 8) == ["2026-11-01", "2026-11-30"])
        #expect(try month("2026-03-15") == ["2026-02-01", "2026-02-28"])
        #expect(try month("2027-01-02") == ["2026-12-01", "2026-12-31"])
        #expect(MonthReport.change(130, before: 100) == "+30" + Lang.percent)
        #expect(MonthReport.change(50, before: 100) == "−50" + Lang.percent)
        #expect(MonthReport.change(50, before: 0) == nil)
    }

    @Test func theMonthReportSaysWhatWasSpentAndIsSentOnce() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = try noon("2026-12-03")
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            var posted: [Notice] = []
            store.post = { notice, done in posted.append(notice); done(.sent) }
            let one = store.cost(spend("2026-11-03", "/w/a", 1))
            store.show(Scan(records: [spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3)]))
            let claude = store.providerName("claude")
            let tail = "\nIA principale : \(claude), \(money(4 * one)) (100 %).\nProjet principal : b, \(money(3 * one)).\nJour le plus chargé : 14/11, \(money(3 * one))."
            #expect(store.monthNotice(now: now)?.notice.body == "Novembre : \(money(4 * one))." + tail)  // no October to compare with
            store.show(Scan(records: [spend("2026-10-01", "/w/a", 1), spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3)]))
            #expect(store.monthNotice(now: now)?.notice.body == "Novembre : \(money(4 * one)), +300 % par rapport à octobre." + tail)
            #expect(store.monthNotice(now: now)?.month == "2026-11")

            store.monthReportSent = ""
            store.monthReport = false
            store.checkMonth(now: now)
            #expect(posted.isEmpty)
            store.monthReport = true
            store.checkMonth(now: now)
            store.checkMonth(now: now)
            #expect(posted.count == 1 && store.monthReportSent == "2026-11")
            #expect(posted[0].id == "month 2026-11")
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

    @Test func theSubscriptionValueComparesUseAndPrice() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let v = SubscriptionValue(price: 100, spent: 340)
        #expect(v.saved == 240 && v.multiple == 3.4 && v.paysOff)
        #expect(v.sentence == "Ce mois-ci, ton abonnement t'a fait économiser 240\u{00A0}$.")
        #expect(!SubscriptionValue(price: 100, spent: 40).paysOff)
        keepingPreferences {
            UserDefaults.standard.removeObject(forKey: Hidden.key)
            let store = Store(disk: QuotaDisk(url: dir.appendingPathComponent("quota.json")), start: false)
            let today = Day.string(Date())
            store.show(Scan(records: [spend(today, "/w/a", 2), spend(today, "/w/a", 5, provider: "codex")]))
            store.subscriptionPrice = 0
            #expect(store.subscriptionValue == nil)
            store.subscriptionPrice = 20
            #expect(store.subscriptionValue?.spent == store.cost(spend(today, "/w/a", 2)))  // Claude only
            store.hide(provider: "claude", true)
            #expect(store.subscriptionValue == nil)
        }
    }

    @Test func theModelAdviceComparesWithACheaperModel() {
        let rs = [UsageRecord(provider: "claude", model: "claude-opus-4-8", project: "a", day: "2026-11-02", input: 1, messages: 1, projectKey: "/w/a"),
                  UsageRecord(provider: "claude", model: "claude-fable-5", project: "a", day: "2026-11-02", input: 2, messages: 1, projectKey: "/w/a"),
                  UsageRecord(provider: "claude", model: "claude-sonnet-4-5", project: "a", day: "2026-11-02", input: 3, messages: 1, projectKey: "/w/a")]
        let a = ModelAdvice.make(rs, cost: { _ in 10 }, price: { $0.model == ModelAdvice.cheaper ? 6 : 99 })
        #expect(a.spent == 20 && a.cheaper == 12 && a.families == ["Fable", "Opus"])
        #expect(abs(a.share - 0.4) < 1e-9 && a.isWorthShowing)
        #expect(a.sentence(onPlan: false) == "Avec Sonnet au lieu de Fable et Opus, cette dépense de 20,00\u{00A0}$ aurait coûté 12,00\u{00A0}$ (−40 %).")
        // With a subscription the price does not move: only the quota does, so no dollars.
        #expect(!a.sentence(onPlan: true).contains("$") && a.sentence(onPlan: true).contains("40 %"))
        // Never "cheaper" at a higher price, and too little spend is not worth showing.
        #expect(ModelAdvice.make(rs, cost: { _ in 10 }, price: { _ in 12 }).spent == 0)
        #expect(!ModelAdvice.make(rs, cost: { _ in 1 }, price: { _ in 0.5 }).isWorthShowing)
        // With the real prices, Sonnet is cheaper than Opus.
        let real = ModelAdvice.make([UsageRecord(provider: "claude", model: "claude-opus-4-8", project: "a", day: "2026-11-02", input: 1_000_000, messages: 1, projectKey: "/w/a")],
                                    cost: { Pricing.shared.cost($0) })
        #expect(real.spent > real.cheaper && real.cheaper > 0)
    }

    // MARK: pause, projects week after week, monthly PDF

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

    @Test func projectsAreFollowedWeekAfterWeek() throws {
        let now = try noon("2026-12-03")  // a Thursday
        let cal = Calendar.current
        let starts = ProjectWeeks.starts(now: now, calendar: cal)
        #expect(starts.count == ProjectWeeks.weeks)
        func day(_ week: Int) -> String { Day.string(starts[week]) }
        var rs: [UsageRecord] = []
        for w in 2..<6 { rs.append(spend(day(w), "/w/a", 1)) }   // four usual weeks
        rs.append(spend(day(6), "/w/a", 2))                         // last week: twice as much
        rs.append(spend(day(7), "/w/a", 1))                         // this week
        for (i, k) in ["/w/b", "/w/c", "/w/d", "/w/e", "/w/f", "/w/g"].enumerated() { rs.append(spend(day(6), k, 6 - i)) }
        let cost = { (r: UsageRecord) in Double(r.input) / 1_000_000 }
        let rows = ProjectWeeks.make(rs, cost: cost, name: { ($0 as NSString).lastPathComponent }, now: now, calendar: cal)
        #expect(rows.count == ProjectWeeks.top)
        #expect(!rows.contains { $0.key == "/w/g" })
        let a = try #require(rows.first { $0.key == "/w/a" })
        #expect(a.costs == [0, 0, 1, 1, 1, 1, 2, 1] && a.lastWeek == 2 && a.usual == 1)
        #expect(a.change == "+100" + Lang.percent)
        // A project that started last week has no usual week to compare with.
        #expect(rows.first { $0.key == "/w/b" }?.change == nil)
    }

    @Test func theMonthlyPDFHasTheRightNumbers() throws {
        let cost = { (r: UsageRecord) in Double(r.input) / 1_000_000 }
        let rs = [spend("2026-10-01", "/w/a", 2), spend("2026-11-03", "/w/a", 1), spend("2026-11-14", "/w/b", 3),
                  spend("2026-11-14", "/w/b", 1, provider: "codex")]
        let d = try #require(MonthPDFData.make(rs, month: try noon("2026-11-20"), cost: cost, aiName: { $0.uppercased() },
                                               subscriptionPrice: 2, now: try noon("2026-12-03")))
        #expect(d.key == "2026-11" && d.total == 5 && d.days.count == 30 && d.activeDays == 2)
        #expect(d.change == "+150" + Lang.percent)
        #expect(d.ais.map(\.name) == ["CLAUDE", "CODEX"] && d.projects.map(\.name) == ["b", "a"])
        #expect(d.busiest?.cost == 4 && !d.inProgress)
        #expect(d.subscription == SubscriptionValue(price: 2, spent: 4))
        // Without the month before, no change; an empty month makes no report.
        #expect(MonthPDFData.make(Array(rs.dropFirst()), month: try noon("2026-11-20"), cost: cost, aiName: { $0 })?.change == nil)
        #expect(MonthPDFData.make(rs, month: try noon("2026-09-10"), cost: cost, aiName: { $0 }) == nil)
    }

    @Test func theMonthlyPDFIsWritten() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let d = try #require(MonthPDFData.make([spend("2026-11-03", "/w/a", 1)], month: try noon("2026-11-20"),
                                               cost: { Double($0.input) / 1_000_000 }, aiName: { $0 }))
        let url = dir.appendingPathComponent("r.pdf")
        try MonthPDF.write(d, to: url)
        let data = try Data(contentsOf: url)
        #expect(data.starts(with: Array("%PDF".utf8)) && data.count > 1000)
    }
}
