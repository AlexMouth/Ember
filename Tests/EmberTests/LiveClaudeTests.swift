import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

// MARK: - Live Claude quota, through Claude Code

@Suite struct LiveClaudeTests {
    func parse(_ json: String) throws -> Result<[QuotaWindow], LiveError> {
        LiveClaude.parse(try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
    }

    @Test func parsesBothWindows() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":[],"seven_day_opus":null,
         "five_hour":{"utilization":44,"resets_at":"2026-12-01T01:20:00.123456+00:00"},
         "seven_day":{"utilization":57.5,"resets_at":"2026-12-03T08:00:00Z"}}}
        """#).get()
        #expect(q.map(\.label) == ["5 h", "7 j"])
        #expect(q.map(\.usedPercent) == [44, 57.5])
        #expect(q.allSatisfy { $0.provider == "claude" && $0.resetsAt != nil })
        let reset = try #require(q[0].resetsAt)
        #expect(abs(reset.timeIntervalSince(try #require(Day.parse("2026-12-01T01:20:00Z")))) < 1)
    }

    @Test func windowsMayBeEmpty() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":null,"five_hour":null,
         "seven_day":{"utilization":10,"resets_at":null}}}
        """#).get()
        #expect(q.count == 1 && q[0].label == "7 j" && q[0].resetsAt == nil)
        #expect(try parse(#"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":null}}}"#).get().isEmpty)
    }

    @Test func readsTheLimitsOfEachModel() throws {
        let q = try parse(#"""
        {"rate_limits_available":true,"rate_limits":{"limits":[],
         "five_hour":{"utilization":10,"resets_at":null},"seven_day":{"utilization":20,"resets_at":null},
         "seven_day_opus":{"utilization":30,"resets_at":"2026-12-03T08:00:00Z"},"seven_day_sonnet":"odd",
         "model_scoped":[{"display_name":"Fable","utilization":40,"resets_at":null},{"display_name":"Opus","utilization":31},
                         {"display_name":"a|b@c","utilization":5},{"display_name":"Bad","utilization":"x"},{"utilization":3},
                         {"display_name":"|@","utilization":1}]}}
        """#).get()
        // Opus is read once; what cannot be read is left out without losing the rest.
        #expect(q.map(\.label) == ["5 h", "7 j", "7 j Opus", "7 j Fable", "7 j abc"])
        #expect(q.map(\.usedPercent) == [10, 20, 30, 40, 5])
        #expect(q[2].resetsAt != nil)
        #expect(q.map(\.title) == ["Session 5 h", "Hebdomadaire", "Hebdomadaire · Opus", "Hebdomadaire · Fable", "Hebdomadaire · abc"])
        #expect(q.map(\.windowMinutes) == [300, 10_080, 10_080, 10_080, 10_080])
        #expect(q.map(\.scope) == [nil, nil, "Opus", "Fable", "abc"])
        #expect(primaryQuota(q)?.label == "7 j")
        #expect(primaryQuota(Array(q.reversed().dropLast(2)) + [q[0]])?.label == "5 h")  // a model's limit is never the main one
        #expect(LiveClaude.scopeName("  Opus   4  ") == "Opus 4")
    }

    /// Anything unclear must be an error, never a made-up level.
    @Test func refusesWhatIsNotAFreshReading() throws {
        #expect(try parse(#"{"rate_limits_available":false,"rate_limits":null}"#).problem?.kind == .unavailable)
        for bad in [
            #"{"rate_limits_available":true,"rate_limits":null}"#,
            #"{"rate_limits_available":true}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[]}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":"44"}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":"44"}}}"#,
            #"{"rate_limits_available":true,"rate_limits":{"limits":[],"five_hour":{"utilization":44,"resets_at":"soon"}}}"#,
            // Cached level (up to 1 h old): no `limits`, even if `model_scoped` is there.
            #"{"rate_limits_available":true,"rate_limits":{"model_scoped":[],"five_hour":{"utilization":44,"resets_at":null}}}"#,
            "{}",
        ] {
            #expect(try parse(bad).problem?.kind == .failed, "\(bad)")
        }
    }

    @Test func readsOnlyControlResponses() {
        func response(_ s: String) -> (id: String, answer: Result<[String: Any], LiveError>)? { LiveClaude.response(in: Data(s.utf8)) }
        #expect(response("not json") == nil)
        #expect(response(#"{"type":"system","subtype":"init"}"#) == nil)
        let ok = response(#"{"type":"control_response","response":{"subtype":"success","request_id":"usage","response":{"a":1}}}"#)
        #expect(ok?.id == "usage" && ok?.answer.problem == nil)
        let refused = response(#"{"type":"control_response","response":{"subtype":"error","request_id":"usage","error":"unknown"}}"#)
        #expect(refused?.answer.problem?.kind == .failed)
    }

    @Test func repeatedFailuresAreSpacedOut() {
        #expect([0, 1, 2, 3, 4, 50].map { LiveClaude.delay(failures: $0) } == [240, 240, 480, 960, 1800, 1800])
    }

    // MARK: finding and starting Claude Code

    /// Writes an executable script and returns its path.
    func fake(_ body: String, at url: URL, date: Date = Date()) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755, .modificationDate: date], ofItemAtPath: url.path)
        return url.path
    }

    @Test func picksTheNewestInstall() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ClaudeCLI.locate(home: dir.path, systemDirs: []) == nil)
        func bin(_ p: String) -> URL { dir.appendingPathComponent(p + "/claude") }
        _ = try fake("", at: bin(".local/bin"), date: Date(timeIntervalSince1970: 1_000))
        _ = try fake("", at: bin(".nvm/versions/node/v24.1.0/bin"), date: Date(timeIntervalSince1970: 2_000))
        // The date that counts is the one of the real file behind a link.
        let real = try fake("", at: dir.appendingPathComponent("lib/real"), date: Date(timeIntervalSince1970: 3_000))
        let link = bin(".nvm/versions/node/v9.0.0/bin")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: real)
        // Not executable: ignored, however recent.
        let plain = try fake("", at: bin(".bun/bin"))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain)
        #expect(ClaudeCLI.locate(home: dir.path, systemDirs: []) == link.path)
    }

    @Test func environmentIsMinimal() {
        let env = ClaudeCLI.environment(for: "/x/bin/claude")
        #expect(Set(env.keys).isSubset(of: ["HOME", "USER", "LOGNAME", "PATH", "DISABLE_AUTOUPDATER", "TMPDIR"]))
        #expect(env["PATH"]?.hasPrefix("/x/bin:") == true)
    }

    @Test func asksAndIgnoresOtherLines() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Answers each request only once it has been received, then notes that its input was closed.
        let path = try fake(#"""
        read -r a; case "$a" in *initialize*) ;; *) exit 1;; esac
        echo 'noise'; echo '{"type":"system"}'
        echo '{"type":"control_response","response":{"subtype":"success","request_id":"init","response":{}}}'
        read -r b; case "$b" in *get_usage*) ;; *) exit 1;; esac
        printf '{"type":"control_response","response":{"subtype":"success",'
        sleep 0.2
        echo '"request_id":"usage","response":{"ok":true}}}'
        read -r c || echo closed > ended
        """#, at: dir.appendingPathComponent("claude"))
        let answer = try LiveClaude.ask(path, cwd: dir.path, timeout: 10, exitGrace: 5).get()
        #expect(answer["ok"] as? Bool == true)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("ended").path))
    }

    @Test func survivesAnEarlyExit() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = try fake("exit 1", at: dir.appendingPathComponent("claude"))
        for _ in 0..<5 { #expect(LiveClaude.ask(path, cwd: dir.path, timeout: 5, exitGrace: 1).problem?.kind == .failed) }
        #expect(LiveClaude.ask(dir.path + "/missing", cwd: dir.path).problem?.kind == .failed)
    }

    @Test func givesUpOnASilentProcess() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Ignores the end of its input and SIGTERM: only SIGKILL stops it.
        let path = try fake("echo $$ > pid; trap '' TERM; while :; do sleep 0.1; done", at: dir.appendingPathComponent("claude"))
        let start = ContinuousClock.now
        #expect(LiveClaude.ask(path, cwd: dir.path, timeout: 1.5, exitGrace: 0.3).problem?.kind == .failed)
        let took = start.duration(to: .now)
        #expect(took > .seconds(1.4) && took < .seconds(6))
        let pid = try #require(Int32(try String(contentsOf: dir.appendingPathComponent("pid"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        Thread.sleep(forTimeInterval: 0.5)
        #expect(kill(pid, 0) == -1)
    }

    @Test func terminalScriptQuotesThePath() {
        #expect(ClaudeLink.script(login: true, path: nil).hasSuffix("\nclaude /login\n"))
        let s = ClaudeLink.script(login: false, path: "/Users/l'ami $x/bin/claude")
        #expect(s.contains(#"export PATH='/Users/l'\''ami $x/bin':"$PATH""#))
        #expect(s.hasSuffix(#"'/Users/l'\''ami $x/bin/claude'"# + "\n"))
    }
}

@Suite struct MenuBarTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    /// `left`: hours before the reset. `age`: seconds since the last reading.
    private func info(_ label: String, used: Double, left: Double = 2, age: Double = 60) -> QuotaInfo {
        let reset = now.addingTimeInterval(left * 3600)
        return QuotaInfo(q: QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"),
                         samples: [QuotaSample(provider: "claude", label: label, t: now.timeIntervalSince1970 - age, used: used,
                                               resets: reset.timeIntervalSince1970, src: "live")], now: now)
    }

    private func make(_ infos: [QuotaInfo], mode: String = "auto", tint: Bool = true, gauge: Bool = true) -> MenuBarState {
        .make(mode: mode, tint: tint, gauge: gauge, provider: "Claude Code", infos: infos, cost: "$4")
    }

    @Test func textColorAndGaugeFollowTheMostCriticalWindow() {
        let session = make([info("5 h", used: 96), info("7 j", used: 40)])
        #expect(session.text == "5 h · 4 %" && session.level == 2 && session.step == 1 && !session.dimmed)
        #expect(session.description == "Ember, Claude Code, Session 5 h : 4 % de quota restant")
        let week = make([info("5 h", used: 10), info("7 j", used: 85)])
        #expect(week.text == "7 j · 15 %" && week.level == 1 && week.step == 3)
        #expect(make([info("7 j", used: 40)]).text == "7 j · 60 %")
    }

    @Test func shortestWindowWinsTies() {
        for infos in [[info("5 h", used: 50), info("7 j", used: 50)], [info("7 j", used: 50), info("5 h", used: 50)]] {
            #expect(MenuBarState.tightest(infos)?.q.label == "5 h")
        }
        // Above the limit is still 0 % left.
        #expect(MenuBarState.tightest([info("7 j", used: 104), info("5 h", used: 100)])?.q.label == "5 h")
    }

    @Test func endedWindowsAreIgnored() {
        #expect(make([info("5 h", used: 100, left: 0), info("7 j", used: 40)]).text == "7 j · 60 %")
        #expect(make([info("5 h", used: 100, left: -1)]) == MenuBarState(text: "$4"))
    }

    @Test func oldReadingIsMarkedButStillCounts() {
        let old = make([info("5 h", used: 90, age: 1801), info("7 j", used: 40)])
        #expect(old.text == "5 h · 10 % ?" && old.level == 1 && old.dimmed)
        #expect(old.description.contains("10 % de quota restant, relevé du "))
        // A plain icon says nothing about the quota: nothing to fade.
        #expect(!make([info("5 h", used: 90, age: 1801)], tint: false, gauge: false).dimmed)
        #expect(!make([info("5 h", used: 90, age: 1800)]).dimmed)
    }

    @Test func modes() {
        let infos = [info("5 h", used: 90)]
        #expect(make(infos, mode: "quota").text == "5 h · 10 %")
        #expect(make(infos, mode: "cost").text == "$4")
        #expect(make(infos, mode: "icon").text == "")
        #expect(make(infos, mode: "icon").level == 1)
        #expect(make([], mode: "auto") == MenuBarState(text: "$4"))
        #expect(make([], mode: "quota") == MenuBarState(text: "—"))
        let plain = make(infos, tint: false, gauge: false)
        #expect(plain.level == nil && plain.step == nil && plain.gauge == nil)
    }

    /// VoiceOver must get the new percentage even when neither the icon nor the text changes.
    @Test func descriptionChangesOnItsOwn() {
        let a = make([info("5 h", used: 50)], mode: "icon"), b = make([info("5 h", used: 51)], mode: "icon")
        #expect(a.text == b.text && a.level == b.level && a.step == b.step)
        #expect(a != b && a.description != b.description)
    }

    @Test func nextChangeIsTheFirstUpcomingOne() {
        let i = info("5 h", used: 50, left: 2, age: 600)
        #expect(i.staleAt == now.addingTimeInterval(1200))
        #expect(QuotaMath.nextChange([i], estimate: nil, now: now) == i.staleAt)
        // Already old: only the end of the window is left.
        #expect(QuotaMath.nextChange([info("5 h", used: 50, age: 4000)], estimate: nil, now: now) == now.addingTimeInterval(7200))
        let estimate = SessionEstimate(used: 10, resetsAt: now.addingTimeInterval(300))
        #expect(QuotaMath.nextChange([i], estimate: estimate, now: now) == estimate.resetsAt)
        #expect(QuotaMath.nextChange([], estimate: nil, now: now) == nil)
        var log = i.q
        log.source = "journal local"
        #expect(QuotaInfo(q: log, samples: i.samples, now: now).staleAt == nil)
    }
}
