import AppKit
import CryptoKit
import SwiftUI

/// Self-update from GitHub Releases: checks the latest release, downloads the ZIP,
/// verifies its Ed25519 signature (`.sig` asset) against the public key built into Ember,
/// checks the code signature and bundle identity, then swaps the bundle atomically once Ember has quit.
/// The old version comes back if the new one does not start.
/// The `.sha256` asset is no longer trusted: it comes from the same release as the ZIP, so anyone
/// able to replace one could replace the other. Only the holder of the private key can sign.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repo = "AlexMouth/Ember"
    /// Public half of the release signing key (scripts/sign_update.swift pubkey).
    nonisolated static let publicKey = "gJi2mKJKM6UKmBVkZt/l5WT64sH1Z3fI2EPVa6G94k0="

    enum State: Equatable {
        case idle, checking, upToDate
        case available(version: String, url: URL)
        case downloading(Double)  // 0...1
        case installing
        case failed(String)
    }

    /// What a check found.
    enum Found: Equatable {
        case update(version: String, url: URL)
        case nothing
        case failure(String)
    }

    /// The state after a check. Its answer may come late: it never replaces a download or an installation,
    /// and a failed check never hides an update already found.
    nonisolated static func next(_ state: State, after found: Found, silent: Bool) -> State {
        switch (state, found) {
        case (.downloading, _), (.installing, _): return state
        case (_, .update(let version, let url)): return .available(version: version, url: url)
        case (.available, .failure): return state
        case (_, .failure(let message)): return silent ? state : .failed(message)
        // A check asked by the user is still waiting for its own answer.
        case (.checking, .nothing) where silent: return state
        case (.upToDate, .nothing): return state
        case (_, .nothing): return silent ? .idle : .upToDate
        }
    }

    @Published var state: State = .idle
    private var timer: Timer?
    /// URL of the signature asset that goes with the available ZIP.
    private var signatureURL: URL?
    /// Notes of the available update.
    @Published private(set) var notes = ReleaseNotes()

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    var hasUpdate: Bool { if case .available = state { return true } else { return false } }

    func startAutoCheck() {
        check(silent: true)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in Updater.shared.check(silent: true) }
        }
    }

    /// Semantic-version comparison: numeric core first, then a release beats any
    /// pre-release of the same core ("1.0" > "1.0-beta"), then pre-release identifiers
    /// compared one by one (numbers numerically, text lexically).
    nonisolated static func newer(_ a: String, than b: String) -> Bool {
        func split(_ v: String) -> (core: [Int], pre: [Substring]) {
            let v = v.hasPrefix("v") ? v.dropFirst() : Substring(v)
            let noBuild = v.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first ?? v
            let parts = noBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            let core = parts[0].split(separator: ".").map { Int($0) ?? 0 }
            let pre = parts.count > 1 ? parts[1].split(separator: ".") : []
            return (core, pre)
        }
        let x = split(a), y = split(b)
        for i in 0..<max(x.core.count, y.core.count) {
            let l = i < x.core.count ? x.core[i] : 0, r = i < y.core.count ? y.core[i] : 0
            if l != r { return l > r }
        }
        switch (x.pre.isEmpty, y.pre.isEmpty) {
        case (true, true): return false
        case (true, false): return true
        case (false, true): return false
        default: break
        }
        for i in 0..<max(x.pre.count, y.pre.count) {
            guard i < x.pre.count else { return false }
            guard i < y.pre.count else { return true }
            let l = x.pre[i], r = y.pre[i]
            if l == r { continue }
            switch (Int(l), Int(r)) {
            case let (li?, ri?): return li > ri
            case (.some, nil): return false   // numeric identifiers sort before text
            case (nil, .some): return true
            default: return l > r
            }
        }
        return false
    }

    /// True when `signature` (base64 text of a `.sig` asset) is a valid Ed25519 signature of `data`
    /// by the key whose public half is `key` (base64).
    nonisolated static func isSigned(_ data: Data, signature: String, key: String = publicKey) -> Bool {
        guard let raw = Data(base64Encoded: key), let pk = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return pk.isValidSignature(sig, for: data)
    }

    /// Requests carry no cookies, no credentials and leave nothing in the disk cache.
    nonisolated static let session = URLSession(configuration: .ephemeral)

    func check(silent: Bool = false) {
        switch state { case .checking, .downloading, .installing: return; default: break }
        if !silent { state = .checking }
        Task {
            var signature: URL?
            var notes = ReleaseNotes()
            var found = Found.nothing
            do {
                var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                req.timeoutInterval = 15
                let (data, resp) = try await Self.session.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200,
                      let j = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = j["tag_name"] as? String else {
                    throw Self.error(tr("Impossible de lire la dernière version (dépôt privé ou hors ligne).", "Can't read the latest version (private repository or offline)."))
                }
                let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let urls = (j["assets"] as? [[String: Any]] ?? []).compactMap { $0["browser_download_url"] as? String }
                let zip = urls.first { $0.hasSuffix(".zip") }
                if Self.newer(v, than: current), let z = zip, let u = URL(string: z) {
                    signature = urls.first { $0 == z + ".sig" }.flatMap(URL.init(string:))
                    notes = ReleaseNotes(j["body"] as? String)
                    found = .update(version: v, url: u)
                }
            } catch {
                found = .failure(error.localizedDescription)
            }
            let next = Self.next(state, after: found, silent: silent)
            if case .update(let v, let u) = found, next == .available(version: v, url: u) {
                signatureURL = signature
                self.notes = notes
            }
            // GitHub no longer offers the version that did not start: nothing left to warn about.
            if found == .nothing, failed != nil {
                failed = nil
                UserDefaults.standard.removeObject(forKey: "updateFailed")
            }
            state = next
        }
    }

    func install() {
        guard case .available(let version, let url) = state else { return }
        let target = Bundle.main.bundleURL
        guard target.pathExtension == "app", !target.path.contains("/.build/") else {
            state = .failed(tr("Ember ne tourne pas depuis une app installée. Installe-la dans /Applications pour activer la mise à jour.", "Ember isn't running from an installed app. Install it in /Applications to turn on updates."))
            return
        }
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            state = .failed(tr("Dossier d'installation non modifiable : \(target.deletingLastPathComponent().path)", "Install folder can't be changed: \(target.deletingLastPathComponent().path)"))
            return
        }
        guard let sigURL = signatureURL else {
            state = .failed(tr("Cette version n'est pas signée : mise à jour refusée. Télécharge-la manuellement depuis GitHub.", "This version isn't signed: update refused. Download it yourself from GitHub."))
            return
        }
        state = .downloading(0)
        let bundleID = Bundle.main.bundleIdentifier
        Task {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("ember-update-\(UUID().uuidString)")
            do {
                var sigReq = URLRequest(url: sigURL); sigReq.timeoutInterval = 15
                let (sigData, sigResp) = try await Self.session.data(for: sigReq)
                guard (sigResp as? HTTPURLResponse)?.statusCode == 200, sigData.count < 1024 else {
                    throw Self.error(tr("Signature de la mise à jour illisible.", "The update's signature can't be read."))
                }
                let signature = String(decoding: sigData, as: UTF8.self)
                let progress = DownloadProgress { f in Task { @MainActor in
                    if case .downloading = Updater.shared.state { Updater.shared.state = .downloading(f) }
                } }
                let (tmp, resp) = try await Self.session.download(from: url, delegate: progress)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let zip = work.appendingPathComponent("Ember.zip")
                try FileManager.default.moveItem(at: tmp, to: zip)
                let newApp = try await Task.detached(priority: .userInitiated) {
                    try Self.verifyAndExtract(zip: zip, work: work, signature: signature, bundleID: bundleID, version: version)
                }.value
                state = .installing
                try Self.launchSwap(target: target, newApp: newApp, work: work, version: version)
                NSApp.terminate(nil)
            } catch {
                try? FileManager.default.removeItem(at: work)
                state = .failed(error.localizedDescription)
            }
        }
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

    private static func launchSwap(target: URL, newApp: URL, work: URL, version: String) throws {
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

    /// Confirms an update once Ember has run for 10 seconds and finished its first reading, where a
    /// new version is the most likely to crash. A very long reading is not waited for beyond a minute.
    func confirmStart(when read: @escaping @MainActor () -> Bool) {
        let app = Bundle.main.bundleURL
        guard !SnapshotMode.on, FileManager.default.fileExists(atPath: Self.previous(for: app).path) else { return }
        Task {
            for second in 1...60 {
                try? await Task.sleep(for: .seconds(1))
                if second >= 10, read() { break }
            }
            await Task.detached { Self.confirmStart(of: app) }.value
        }
    }

    /// The version that did not start, when this one was opened in its place.
    nonisolated static func failedVersion(in arguments: [String]) -> String? {
        guard let i = arguments.firstIndex(of: failedArgument), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    /// The last version that did not start. Kept, so that the warning also shows after a restart.
    @Published private(set) var failed: String? = UserDefaults.standard.string(forKey: "updateFailed")

    func readFailure(in arguments: [String] = CommandLine.arguments) {
        guard !SnapshotMode.on, let v = Self.failedVersion(in: arguments) else { return }
        failed = v
        UserDefaults.standard.set(v, forKey: "updateFailed")
    }

    var warning: String? { Self.warning(failed: failed, current: current, state: state) }

    /// What to say about a version that did not start. It also shows offline, when the update itself
    /// cannot be found again, but not once this version or a newer one is installed.
    nonisolated static func warning(failed: String?, current: String, state: State) -> String? {
        guard let failed, newer(failed, than: current) else { return nil }
        switch state {
        case .available(let v, _) where v == failed:
            return tr("Elle n'a pas démarré. Ember est revenu à la version \(current).", "It didn't start. Ember went back to version \(current).")
        case .idle, .checking, .failed:
            return tr("La version \(failed) n'a pas démarré. Ember est revenu à la version \(current).", "Version \(failed) didn't start. Ember went back to version \(current).")
        case .available, .upToDate, .downloading, .installing: return nil
        }
    }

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

    private nonisolated static func error(_ m: String) -> NSError {
        NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: m])
    }

    private nonisolated static func run(_ exe: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        if p.terminationStatus != 0 { throw error(tr("\((exe as NSString).lastPathComponent) a échoué", "\((exe as NSString).lastPathComponent) failed")) }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
    let onProgress: (Double) -> Void
    init(_ f: @escaping (Double) -> Void) { onProgress = f }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) {
        if e > 0 { onProgress(Double(w) / Double(e)) }
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo l: URL) {}
}

/// Status line + action button, reused in the popover and in Settings.
struct UpdateRow: View {
    @ObservedObject var up = Updater.shared
    /// Where the notes are read instead of here.
    var openNotes: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            status
            if let warning = up.warning {
                Text(warning).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if case .available(let v, _) = up.state {
                if let openNotes {
                    Button(tr("Voir les nouveautés", "See what's new"), action: openNotes).buttonStyle(.link).font(.caption)
                } else {
                    ReleaseNotesView(notes: up.notes).id(v)  // a new version starts at the top again
                }
            }
        }
    }

    private var status: some View {
        HStack(spacing: 8) {
            switch up.state {
            case .idle, .upToDate:
                Text(up.state == .upToDate ? tr("Ember est à jour (v\(up.current))", "Ember is up to date (v\(up.current))") : "Version \(up.current)").foregroundStyle(.secondary)
                Spacer()
                Button(tr("Rechercher", "Check")) { up.check() }
            case .checking:
                ProgressView().controlSize(.small); Text(tr("Recherche…", "Checking…")).foregroundStyle(.secondary); Spacer()
            case .available(let v, _):
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(EmberTokens.Colors.accent).accessibilityHidden(true)
                Text(tr("Version \(v) disponible", "Version \(v) available")).fontWeight(.medium)
                Spacer()
                Button(up.failed == v ? tr("Réessayer", "Try again") : tr("Mettre à jour", "Update")) { up.install() }.emberProminent().tint(EmberTokens.Colors.accent)
            case .downloading(let f):
                ProgressView(value: f).frame(width: 90)
                Text(tr("Téléchargement \(Int(f * 100)) %", "Downloading \(Int(f * 100))%")).foregroundStyle(.secondary).monospacedDigit(); Spacer()
            case .installing:
                ProgressView().controlSize(.small); Text(tr("Installation, redémarrage…", "Installing, restarting…")).foregroundStyle(.secondary); Spacer()
            case .failed(let m):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(EmberTokens.Colors.danger).accessibilityHidden(true)
                Text(m).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(tr("Réessayer", "Try again")) { up.state = .idle; up.check() }
            }
        }.font(.callout)
    }
}

/// Shown in the popover while an update is available or in progress, or after one that did not start.
struct UpdateBanner: View {
    @ObservedObject var up = Updater.shared
    var openNotes: () -> Void
    var body: some View {
        switch up.state {
        case .available, .downloading, .installing: UpdateRow(openNotes: openNotes).padding(10).emberCard(radius: 10)
        default: if up.warning != nil { UpdateRow(openNotes: openNotes).padding(10).emberCard(radius: 10) }
        }
    }
}
