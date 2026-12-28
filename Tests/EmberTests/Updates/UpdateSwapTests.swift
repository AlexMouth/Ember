import Foundation
import Testing

@testable import Ember

/// Runs the real script on fake apps (shell scripts), opened by a fake `open`.
@Suite struct UpdateSwapTests {
    /// The folder has a space and characters that are special to the shell and to regular expressions.
    private struct Lab {
        let dir: URL, work: URL, app: URL, new: URL, opener: URL, log: URL

        /// `start` is what the new version does when opened, `open` what the opener does before opening anything.
        init(start: String, open: String = "") throws {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("ember-swap-\(UUID().uuidString)")
            dir = root.appendingPathComponent("Mes apps [$1] (a+b)")
            work = root.appendingPathComponent("work")
            app = dir.appendingPathComponent("Ember.app")
            new = work.appendingPathComponent("out/Ember.app")
            opener = root.appendingPathComponent("open")
            log = root.appendingPathComponent("log")
            try Self.bundle(app, "old", "")
            try Self.bundle(new, "new", start)
            try Self.script(opener, """
            echo "open $*" >> "\(log.path)"
            W=; if [ "$1" = "-W" ]; then W=1; shift; fi
            \(open)
            "$1/Contents/MacOS/Ember"
            exit 0
            """)
        }

        private static func script(_ url: URL, _ text: String) throws {
            try Data("#!/bin/sh\n\(text)\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }

        private static func bundle(_ url: URL, _ name: String, _ start: String) throws {
            let bin = url.appendingPathComponent("Contents/MacOS")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try Data(name.utf8).write(to: url.appendingPathComponent("Contents/name"))
            try script(bin.appendingPathComponent("Ember"), "D=\"$(dirname \"$0\")/../../..\"\n" + start)
        }

        func run(pid: Int32 = 99_999_999) async throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", Updater.swapScript, "sh", app.path, new.path, work.path, String(pid), "9.0", opener.path]
            p.standardError = FileHandle.nullDevice
            // `waitUntilExit` can miss the end of a very short process and wait forever.
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                p.terminationHandler = { _ in c.resume() }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
            }
        }

        var installed: String? { try? String(contentsOf: app.appendingPathComponent("Contents/name"), encoding: .utf8) }
        var opened: [String] {
            ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n")
                .map { $0.replacingOccurrences(of: app.path, with: "APP") }
        }
        /// Whatever the case, only the app is left.
        var clean: Bool {
            (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) == ["Ember.app"]
                && !FileManager.default.fileExists(atPath: work.path)
        }
    }

    /// Same renames as `Updater.confirmStart`.
    private static let confirms = #"mv "$D/.Ember-previous.app" "$D/.Ember-update.app" && rm -rf "$D/.Ember-update.app""#
    private static let back = "open APP --args --update-failed 9.0"

    @Test func keepsAVersionThatConfirms() async throws {
        let lab = try Lab(start: Self.confirms + "; sleep 1")
        try await lab.run()
        #expect(lab.installed == "new")
        #expect(lab.opened == ["open -W APP"])
        // The script ends as soon as the old version is renamed: the new one may still be erasing it.
        for _ in 0..<50 where !lab.clean { try await Task.sleep(for: .milliseconds(100)) }
        #expect(lab.clean)
    }

    @Test func comesBackWhenTheNewVersionStopsEarly() async throws {
        for start in ["exit 1", "sleep 2; kill -9 $$"] {
            let lab = try Lab(start: start)
            try await lab.run()
            #expect(lab.installed == "old")
            #expect(lab.opened == ["open -W APP", Self.back])
            #expect(lab.clean)
        }
    }

    @Test func comesBackWhenTheNewVersionCannotBeOpened() async throws {
        let lab = try Lab(start: Self.confirms, open: #"[ -n "$W" ] && exit 1"#)
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.opened == ["open -W APP", "open -W APP", "open -W APP", Self.back])
        #expect(lab.clean)
    }

    @Test func aFailureToOpenMayBeTemporary() async throws {
        let lab = try Lab(start: Self.confirms, open: #"[ -e "$0.tried" ] || { touch "$0.tried"; exit 1; }"#)
        try await lab.run()
        #expect(lab.installed == "new")
        #expect(lab.opened == ["open -W APP", "open -W APP"])
        #expect(lab.clean)
    }

    @Test func aFailedCopyKeepsTheOldVersion() async throws {
        let lab = try Lab(start: Self.confirms)
        try FileManager.default.removeItem(at: lab.new)
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.opened == ["open APP"])
        #expect(lab.clean)
    }

    @Test func leftoversOfAnOlderUpdateAreReplaced() async throws {
        let lab = try Lab(start: "exit 1")
        for url in [Updater.stage(for: lab.app), Updater.previous(for: lab.app)] {
            try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        }
        try await lab.run()
        #expect(lab.installed == "old")
        #expect(lab.clean)
    }

    @Test func confirmingRemovesOnlyThePreviousVersion() throws {
        let lab = try Lab(start: "")
        let fm = FileManager.default
        Updater.confirmStart(of: lab.app)  // nothing to confirm
        #expect(lab.installed == "old")
        for url in [Updater.stage(for: lab.app), Updater.previous(for: lab.app)] {
            try fm.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        }
        Updater.confirmStart(of: lab.dir.appendingPathComponent("ember"))  // not an app
        #expect(fm.fileExists(atPath: Updater.previous(for: lab.app).path))
        Updater.confirmStart(of: lab.app)
        #expect(try fm.contentsOfDirectory(atPath: lab.dir.path) == ["Ember.app"])
        #expect(lab.installed == "old")
    }

    @Test func readsTheVersionThatFailed() {
        #expect(Updater.failedVersion(in: ["Ember", "--update-failed", "9.0"]) == "9.0")
        #expect(Updater.failedVersion(in: ["Ember", "--update-failed"]) == nil)
        #expect(Updater.failedVersion(in: ["Ember"]) == nil)
    }
}
