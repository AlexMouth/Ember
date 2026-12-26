import Foundation

/// Installing a downloaded update: checking the archive, then swapping the two versions once Ember has quit.
extension Updater {
    /// Checks the archive's Ed25519 signature, unpacks it and validates the bundle inside
    /// (code signature, identifier, version). Runs off the main thread: ditto can take seconds.
    nonisolated static func verifyAndExtract(zip: URL, work: URL, signature: String, bundleID: String?, version: String) throws -> URL {
        let data = try Data(contentsOf: zip, options: .mappedIfSafe)
        guard isSigned(data, signature: signature) else {
            throw error(tr("La signature de la mise à jour est invalide : installation annulée.", "The update's signature is invalid: install canceled."))
        }
        let out = work.appendingPathComponent("out")
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        let newApp = out.appendingPathComponent("Ember.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else { throw error(tr("Archive invalide : Ember.app introuvable.", "Invalid archive: Ember.app not found.")) }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])
        let info = Bundle(url: newApp)?.infoDictionary
        guard info?["CFBundleIdentifier"] as? String == bundleID else {
            throw error(tr("L'archive ne contient pas Ember (identifiant différent).", "The archive doesn't contain Ember (different identifier)."))
        }
        guard (info?["CFBundleShortVersionString"] as? String) == version else {
            throw error(tr("La version de l'archive ne correspond pas à la release \(version).", "The archive's version doesn't match release \(version)."))
        }
        return newApp
    }

    nonisolated static func error(_ m: String) -> NSError {
        NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: m])
    }

    private nonisolated static func run(_ exe: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw error(tr("\((exe as NSString).lastPathComponent) a échoué", "\((exe as NSString).lastPathComponent) failed")) }
    }

    /// The bundles that only exist during an update, next to the app. While `previous` is there,
    /// the new version has not proved yet that it works (see `confirmStart`).
    nonisolated static func stage(for app: URL) -> URL { app.deletingLastPathComponent().appendingPathComponent(".Ember-update.app") }
    nonisolated static func previous(for app: URL) -> URL { app.deletingLastPathComponent().appendingPathComponent(".Ember-previous.app") }

    /// Argument given to the old version when it comes back, followed by the version that did not start.
    nonisolated static let failedArgument = "--update-failed"

    /// Runs after Ember quits. The new bundle is first copied next to the old one, then
    /// the two are swapped with renames (same volume, so each step is atomic). If any step
    /// fails the old bundle is put back.
    /// The old bundle is kept until the new version removes it itself (see `confirmStart`). If the new
    /// version cannot be opened, or stops before that, the old one is put back and opened.
    /// A version that is still running is never stopped, even when it takes long to confirm.
    /// Arguments: app, new app, work folder, process to wait for, new version, opener (`/usr/bin/open`).
    nonisolated static let swapScript = """
    T="$1"; N="$2"; W="$3"; PID="$4"; V="$5"; OPEN="$6"; D="$(dirname "$T")"
    STAGE="$D/.Ember-update.app"; OLD="$D/.Ember-previous.app"; SWAPPED=
    i=0; while kill -0 "$PID" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.2; i=$((i+1)); done
    if ! kill -0 "$PID" 2>/dev/null; then
      rm -rf "$STAGE" "$OLD"
      # mv would move a bundle inside a leftover folder instead of renaming it.
      if [ ! -e "$STAGE" ] && [ ! -e "$OLD" ] && ditto "$N" "$STAGE" && xattr -cr "$STAGE" && mv "$T" "$OLD"; then
        if mv "$STAGE" "$T"; then SWAPPED=1; else mv "$OLD" "$T"; fi
      fi
      rm -rf "$STAGE"
    fi
    rm -rf "$W"
    if [ -z "$SWAPPED" ]; then "$OPEN" "$T"; exit; fi
    # open -W ends when the app does. It fails when the app could not be opened, which may be temporary.
    n=0
    while [ $n -lt 3 ]; do
      n=$((n+1))
      "$OPEN" -W "$T" & WAITER=$!
      while [ -e "$OLD" ] && kill -0 $WAITER 2>/dev/null; do sleep 0.5; done
      if [ ! -e "$OLD" ]; then kill $WAITER 2>/dev/null; exit; fi
      wait $WAITER && break
      sleep 1
    done
    # open can also fail although the app did start, when it is slow to answer.
    while [ -e "$OLD" ] && ps -axww -o comm= | grep -Fq "$T/Contents/MacOS/"; do sleep 1; done
    [ -e "$OLD" ] || exit
    rm -rf "$STAGE"
    if [ ! -e "$STAGE" ] && mv "$T" "$STAGE"; then
      if mv "$OLD" "$T"; then rm -rf "$STAGE"; "$OPEN" "$T" --args \(failedArgument) "$V"; exit; fi
      mv "$STAGE" "$T"
    fi
    "$OPEN" "$T"
    """

    static func launchSwap(target: URL, newApp: URL, work: URL, version: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", swapScript, "sh", target.path, newApp.path, work.path,
                       String(ProcessInfo.processInfo.processIdentifier), version, "/usr/bin/open"]
        try p.run()
    }

    /// Tells the script of an update that this version works, by removing the previous one.
    /// The rename comes first: the previous version is never seen half deleted.
    nonisolated static func confirmStart(of app: URL) {
        let fm = FileManager.default, old = previous(for: app), stage = stage(for: app)
        guard app.pathExtension == "app", fm.fileExists(atPath: old.path) else { return }
        try? fm.removeItem(at: stage)
        guard (try? fm.moveItem(at: old, to: stage)) != nil else { return }
        try? fm.removeItem(at: stage)
    }
}
