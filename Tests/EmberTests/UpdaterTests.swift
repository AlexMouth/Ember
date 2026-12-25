import CryptoKit
import Foundation
import SQLite3
import Testing

@testable import Ember

// MARK: - Updater

@Suite struct UpdaterTests {
    @Test func prereleaseOrdering() {
        #expect(Updater.newer("1.0", than: "1.0-beta"))
        #expect(!Updater.newer("1.0-beta", than: "1.0"))
        #expect(Updater.newer("1.0-beta.2", than: "1.0-beta.1"))
        #expect(Updater.newer("1.0-beta.10", than: "1.0-beta.9"))   // numeric, not lexical
        #expect(Updater.newer("1.0-rc", than: "1.0-beta"))
        #expect(Updater.newer("1.0-alpha.1", than: "1.0-alpha"))   // more identifiers wins
        #expect(Updater.newer("1.0-alpha", than: "1.0-1"))         // text sorts after numbers
    }

    @Test func prefixesAndBuildMetadata() {
        #expect(!Updater.newer("v0.4.2", than: "0.4.2"))
        #expect(Updater.newer("v0.4.3", than: "0.4.2"))
        #expect(!Updater.newer("0.4.2+42", than: "0.4.2+7"))
        #expect(!Updater.newer("1.0.0", than: "1"))
        #expect(Updater.newer("0.10.0", than: "0.9.9"))
    }

    @Test func menuBarAlertLevel() {
        #expect(AppDelegate.alertLevel(used: nil) == 0)
        #expect(AppDelegate.alertLevel(used: 79.9) == 0)
        #expect(AppDelegate.alertLevel(used: 80) == 1)
        #expect(AppDelegate.alertLevel(used: 94.9) == 1)
        #expect(AppDelegate.alertLevel(used: 95) == 2)
        #expect(AppDelegate.alertLevel(used: 120) == 2)
    }

    @Test func aFailedCheckKeepsTheUpdateFound() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        let found = Updater.State.available(version: "9.0", url: url)
        let failure = Updater.Found.failure("hors ligne")
        for silent in [true, false] {
            #expect(Updater.next(found, after: failure, silent: silent) == found)
            #expect(Updater.next(.idle, after: .update(version: "9.0", url: url), silent: silent) == found)
            #expect(Updater.next(.installing, after: failure, silent: silent) == .installing)
            #expect(Updater.next(.installing, after: .update(version: "9.0", url: url), silent: silent) == .installing)
            #expect(Updater.next(.upToDate, after: .nothing, silent: silent) == .upToDate)
        }
        #expect(Updater.next(.idle, after: failure, silent: true) == .idle)
        #expect(Updater.next(.checking, after: failure, silent: false) == .failed("hors ligne"))
        #expect(Updater.next(.checking, after: .nothing, silent: true) == .checking)
        #expect(Updater.next(.checking, after: .nothing, silent: false) == .upToDate)
        #expect(Updater.next(found, after: .nothing, silent: true) == .idle)  // withdrawn release
    }

    @Test func aVersionThatDidNotStartIsAlsoReportedOffline() throws {
        let url = try #require(URL(string: "https://example.com/Ember.zip"))
        func warning(_ state: Updater.State, failed: String? = "0.11.0", current: String = "0.10.0") -> String? {
            Updater.warning(failed: failed, current: current, state: state)
        }
        #expect(warning(.available(version: "0.11.0", url: url)) == "Elle n'a pas démarré. Ember est revenu à la version 0.10.0.")
        for state in [Updater.State.idle, .checking, .failed("hors ligne")] {
            #expect(warning(state) == "La version 0.11.0 n'a pas démarré. Ember est revenu à la version 0.10.0.")
            #expect(warning(state, failed: nil) == nil)
            #expect(warning(state, current: "0.11.0") == nil)   // installed since
            #expect(warning(state, current: "0.12.0") == nil)
        }
        #expect(warning(.available(version: "0.12.0", url: url)) == nil)
        #expect(warning(.upToDate) == nil)
        #expect(warning(.downloading(0.5)) == nil)
        #expect(warning(.installing) == nil)
    }

    @Test func releaseNotesAreCutIntoLines() {
        let notes = ReleaseNotes("Une phrase.\r\n\r\n**À savoir**\n- **Attention :** `rm`\n* Deux\n\n---\n<!-- caché -->\n## Titre\n**a** et **b**\n#12 corrigé\n- \n")
        #expect(notes.lines == [
            .init(kind: .text, text: "Une phrase."),
            .init(kind: .heading, text: "À savoir"),
            .init(kind: .bullet, text: "**Attention :** `rm`"),
            .init(kind: .bullet, text: "Deux"),
            .init(kind: .heading, text: "Titre"),
            .init(kind: .text, text: "**a** et **b**"),
            .init(kind: .text, text: "#12 corrigé"),
        ])
        #expect(!notes.isCut)
        for empty in [nil, "", " \n\t\r\n"] as [String?] { #expect(ReleaseNotes(empty) == ReleaseNotes()) }
    }

    @Test func longReleaseNotesAreCut() {
        let lines = ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines + 1).joined(separator: "\n"))
        #expect(lines.lines.count == ReleaseNotes.maxLines)
        #expect(lines.isCut)
        #expect(!ReleaseNotes(Array(repeating: "- a", count: ReleaseNotes.maxLines).joined(separator: "\n")).isCut)
        let long = ReleaseNotes(String(repeating: "a", count: ReleaseNotes.maxCharacters + 1))
        #expect(long.lines.map(\.text.count) == [ReleaseNotes.maxCharacters])
        #expect(long.isCut)
    }

    @Test func onlyShortReleaseNotesDoNotScroll() {
        #expect(ReleaseNotes().isShort)
        #expect(ReleaseNotes("Une correction :\n- Le calendrier").isShort)
        #expect(!ReleaseNotes(String(repeating: "- a\n", count: 5)).isShort)
        #expect(!ReleaseNotes(String(repeating: "a", count: 301)).isShort)
    }

    @Test func releaseNotesAreOnlyText() {
        let s = ReleaseNotes.styled("**Gras** [lien](https://example.com) ![image](https://example.com/a.png) https://example.com")
        #expect(String(s.characters).hasPrefix("Gras lien image"))
        #expect(s.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        #expect(s.runs.first?.inlinePresentationIntent == .stronglyEmphasized)
        // Characters that reverse the reading order are removed.
        #expect(ReleaseNotes("a\u{202E}b\u{2066}c\u{0007}d").lines.map(\.text) == ["abcd"])
    }

    @Test func signatureVerification() throws {
        let key = Curve25519.Signing.PrivateKey()
        let pub = key.publicKey.rawRepresentation.base64EncodedString()
        let data = Data("Ember.zip contents".utf8)
        let sig = try key.signature(for: data).base64EncodedString()
        #expect(Updater.isSigned(data, signature: sig, key: pub))
        #expect(Updater.isSigned(data, signature: sig + "\n", key: pub))           // trailing newline tolerated
        #expect(!Updater.isSigned(Data("tampered".utf8), signature: sig, key: pub))   // modified archive
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(!Updater.isSigned(data, signature: sig, key: other))                 // signed by someone else
        #expect(!Updater.isSigned(data, signature: "pas du base64", key: pub))
        #expect(!Updater.isSigned(data, signature: sig))                             // not the release key
    }
}

// MARK: - Coming back to the previous version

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
