import Foundation

// Live Claude quota, read through the user's own Claude Code.
//
// Ember never touches the Claude credentials: it starts the installed, unmodified `claude`, asks it for the
// account's usage over its stream-json control protocol (no prompt is ever sent), and closes it.
// Claude Code handles its own sign-in. `get_usage` is experimental: any surprise must end as a LiveError,
// never as a made-up reading.

struct LiveError: Error, Equatable {
    enum Kind: Equatable {
        /// No `claude` found on this Mac.
        case notInstalled
        /// Claude Code says that this account or sign-in has no usage limits to report.
        case unavailable
        /// The reading failed. Claude Code does not say why (network, sign-in, rate limit…).
        case failed
    }
    var kind: Kind = .failed
    var message: String
}

/// Finds Claude Code. An app started from the Finder does not get the shell's PATH, so look in the usual places.
enum ClaudeCLI {
    static let systemDirs = ["/opt/homebrew/bin", "/usr/local/bin"]

    /// Newest install first (by the date of the real file): the one that is kept up to date.
    static func locate(home: String = home, systemDirs: [String] = systemDirs) -> String? {
        let fm = FileManager.default
        var dirs = [".local/bin", ".claude/local", ".npm-global/bin", ".bun/bin", ".volta/bin", "Library/pnpm"]
            .map { home + "/" + $0 } + systemDirs
        // Node version managers: one bin folder per installed version.
        for (root, bin) in [(".nvm/versions/node", "bin"), (".local/share/fnm/node-versions", "installation/bin"),
                            ("Library/Application Support/fnm/node-versions", "installation/bin"),
                            (".local/share/mise/installs/node", "bin"), (".asdf/installs/nodejs", "bin")] {
            let base = home + "/" + root
            dirs += ((try? fm.contentsOfDirectory(atPath: base)) ?? []).sorted().map { "\(base)/\($0)/\(bin)" }
        }
        var best: (path: String, date: Date)?
        for path in dirs.map({ $0 + "/claude" }) {
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard let a = try? fm.attributesOfItem(atPath: real), a[.type] as? FileAttributeType == .typeRegular,
                  fm.isExecutableFile(atPath: real) else { continue }
            let date = a[.modificationDate] as? Date ?? .distantPast
            if best == nil || date > best!.date { best = (path, date) }
        }
        return best?.path
    }

    /// Minimal environment: no API key or Claude variable can leak in and change the account being read.
    static func environment(for path: String) -> [String: String] {
        let mine = ProcessInfo.processInfo.environment
        var env = ["HOME": home, "USER": NSUserName(), "LOGNAME": NSUserName(),
                   // Installs that are Node scripts need the `node` that sits next to them.
                   "PATH": ([(path as NSString).deletingLastPathComponent] + systemDirs
                            + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
                   // A background reading must not update the user's install.
                   "DISABLE_AUTOUPDATER": "1"]
        env["TMPDIR"] = mine["TMPDIR"]
        return env
    }
}

struct LiveReading {
    var windows: [QuotaWindow]
    var at: Date
}

/// One reader for the whole process: at most one `claude` at a time, and spaced-out attempts.
actor LiveClaude {
    static let shared = LiveClaude()

    typealias Outcome = Result<LiveReading, LiveError>
    private var running: Task<Outcome, Never>?
    private var last: (outcome: Outcome, at: ContinuousClock.Instant)?
    private var failures = 0

    /// Seconds to wait before the next attempt. Slightly under the default 5 min refresh, so that a timer firing
    /// a little early is not skipped. Repeated failures back off: each launch forgets the waits that Claude Code
    /// imposes on itself after a refusal.
    static func delay(failures n: Int) -> Double { n <= 1 ? 240 : min(240 * pow(2, Double(min(n, 10) - 1)), 1800) }

    /// A new reading when one is due, else the last outcome. `force` (a click on "Réessayer") only waits 30 s.
    func read(force: Bool = false) async -> Outcome {
        if let running { return await running.value }
        // Looking for a missing Claude Code is cheap: nothing is launched, so there is nothing to space out.
        if let last, last.outcome.problem?.kind != .notInstalled {
            let wait = force ? 30 : Self.delay(failures: failures)
            if last.at.duration(to: .now) < .seconds(wait) { return last.outcome }
        }
        let task = Task.detached(priority: .utility) { await Self.fetch() }
        running = task
        let outcome = await task.value
        running = nil
        last = (outcome, .now)
        failures = outcome.problem == nil ? 0 : failures + 1
        return outcome
    }

    private static func fetch() async -> Outcome {
        guard let path = ClaudeCLI.locate() else {
            return .failure(LiveError(kind: .notInstalled, message: tr("Claude Code est introuvable sur ce Mac.", "Claude Code can't be found on this Mac.")))
        }
        return await withCheckedContinuation { c in
            // Blocking I/O: keep it off Swift's small cooperative pool.
            DispatchQueue.global(qos: .utility).async {
                c.resume(returning: ask(path).flatMap(parse).map { LiveReading(windows: $0, at: Date()) })
            }
        }
    }

    // MARK: protocol

    static let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                            "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--tools", ""]

    /// Starts `claude`, asks for the usage and returns the raw answer. Blocks for up to `timeout`, plus the exit.
    /// The limits are long on purpose: Claude Code may be renewing its sign-in, and killing it
    /// before it has saved the new one could sign the user out.
    /// `cwd` is a fixed, empty folder: no project files or instructions to load.
    static func ask(_ path: String, cwd: String = Paths.support + "/claude",
                    timeout: Double = 60, exitGrace: Double = 10) -> Result<[String: Any], LiveError> {
        try? FileManager.default.createDirectory(atPath: cwd, withIntermediateDirectories: true)

        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.environment = ClaudeCLI.environment(for: path)
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        // Writing to a process that already quit must be an error, not a SIGPIPE that kills Ember.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try p.run() } catch {
            return .failure(LiveError(message: tr("Impossible de lancer Claude Code : \(error.localizedDescription)", "Couldn't start Claude Code: \(error.localizedDescription)")))
        }
        defer {
            // End of input is the normal way out. Signals are a last resort, and only for this process.
            try? input.fileHandleForWriting.close()
            if exited.wait(timeout: .now() + exitGrace) == .timedOut {
                p.terminate()
                if exited.wait(timeout: .now() + exitGrace) == .timedOut, p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
            try? output.fileHandleForReading.close()
        }

        func send(_ id: String, _ request: [String: Any]) -> Bool {
            let message: [String: Any] = ["type": "control_request", "request_id": id, "request": request]
            guard var line = try? JSONSerialization.data(withJSONObject: message) else { return false }
            line.append(10)
            return (try? input.fileHandleForWriting.write(contentsOf: line)) != nil
        }
        let gone = LiveError(message: tr("Claude Code s'est arrêté sans donner le quota. S'il est ancien, mets-le à jour.", "Claude Code stopped without giving the quota. If it's old, update it."))
        guard send("init", ["subtype": "initialize"]) else { return .failure(gone) }

        let fd = output.fileHandleForReading.fileDescriptor
        let deadline = ContinuousClock.now + .seconds(timeout)
        var buffer = Data(), chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            while let end = buffer.firstIndex(of: 10) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[(end + 1)...])
                guard let (id, answer) = response(in: line) else { continue }
                switch (id, answer) {
                case (_, .failure(let e)): return .failure(e)
                case ("init", _): if !send("usage", ["subtype": "get_usage", "skip_behaviors": true]) { return .failure(gone) }
                case ("usage", _): return answer
                default: break
                }
            }
            let left = ContinuousClock.now.duration(to: deadline)
            var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = left > .zero ? poll(&poller, 1, Int32((left / .milliseconds(1)).rounded(.up))) : 0
            if ready < 0, errno == EINTR { continue }
            if ready == 0 { return .failure(LiveError(message: tr("Claude Code n'a pas répondu à temps.", "Claude Code didn't answer in time."))) }
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            guard n > 0, buffer.count < 4_000_000 else { return .failure(gone) }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }

    /// The answer to one of our requests, or nil for any other line (messages, logs, broken JSON).
    static func response(in line: Data) -> (id: String, answer: Result<[String: Any], LiveError>)? {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              o["type"] as? String == "control_response",
              let r = o["response"] as? [String: Any], let id = r["request_id"] as? String else { return nil }
        guard r["subtype"] as? String == "success" else {
            return (id, .failure(LiveError(message: tr("Claude Code n'a pas accepté la demande de quota. S'il est ancien, mets-le à jour.", "Claude Code didn't accept the quota request. If it's old, update it."))))
        }
        return (id, .success(r["response"] as? [String: Any] ?? [:]))
    }

    /// Turns a `get_usage` answer into quota windows.
    static func parse(_ usage: [String: Any]) -> Result<[QuotaWindow], LiveError> {
        let unexpected = LiveError(message: tr("Réponse inattendue de Claude Code : cette version n'est peut-être pas prise en charge.", "Unexpected answer from Claude Code: this version may not be supported."))
        guard let available = usage["rate_limits_available"] as? Bool else { return .failure(unexpected) }
        guard available else {
            return .failure(LiveError(kind: .unavailable, message: tr("Claude Code ne donne pas de quota : il faut qu'il soit connecté avec un abonnement Claude.", "Claude Code gives no quota: it must be signed in with a Claude subscription.")))
        }
        guard let raw = usage["rate_limits"] else { return .failure(unexpected) }
        if raw is NSNull {
            return .failure(LiveError(message: tr("Claude Code n'a pas pu lire le quota, sans préciser pourquoi.", "Claude Code couldn't read the quota, without saying why.")))
        }
        guard let limits = raw as? [String: Any], limits["five_hour"] != nil || limits["seven_day"] != nil else {
            return .failure(unexpected)
        }
        // When the service cannot be reached, Claude Code answers with a level up to 1 h old and leaves `limits` out.
        // Dating that level from now would be wrong. With `limits`, the level is at most 1 min old.
        guard limits["limits"] != nil else {
            return .failure(LiveError(message: tr("Claude Code n'a pas pu obtenir de relevé récent.", "Claude Code couldn't get a recent reading.")))
        }
        var out: [QuotaWindow] = []
        for (key, label) in [("five_hour", "5 h"), ("seven_day", "7 j")] {
            guard let value = limits[key], !(value is NSNull) else { continue }  // no such window right now
            guard let w = value as? [String: Any] else { return .failure(unexpected) }
            guard let level = w["utilization"], !(level is NSNull) else { continue }
            guard let used = level as? Double else { return .failure(unexpected) }
            var reset: Date?
            if let r = w["resets_at"], !(r is NSNull) {
                guard let d = (r as? String).flatMap(Day.parse) else { return .failure(unexpected) }
                reset = d
            }
            out.append(QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"))
        }
        // Weekly limits of one model. They are optional: a field that cannot be read is left out
        // without losing the two main windows.
        var scoped: [(name: String, value: Any?)] = [("Opus", limits["seven_day_opus"]), ("Sonnet", limits["seven_day_sonnet"])]
        if let list = limits["model_scoped"] as? [[String: Any]] {
            scoped += list.compactMap { m in (m["display_name"] as? String).map { (name: $0, value: m as Any?) } }
        }
        for (name, value) in scoped {
            guard let w = value as? [String: Any], let used = w["utilization"] as? Double, let model = scopeName(name) else { continue }
            let label = "7 j " + model
            guard !out.contains(where: { $0.label == label }) else { continue }
            let reset = (w["resets_at"] as? String).flatMap(Day.parse)
            out.append(QuotaWindow(provider: "claude", label: label, usedPercent: used, resetsAt: reset, source: "live"))
        }
        return .success(out)
    }

    /// A model name usable in a window label: letters, digits, spaces, dots and dashes only
    /// (labels are part of the alert and history keys), at most 24 characters.
    static func scopeName(_ raw: String) -> String? {
        let kept = raw.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .-".unicodeScalars.contains($0) }
        let name = String(String.UnicodeScalarView(kept)).split(separator: " ").joined(separator: " ")
        return name.isEmpty ? nil : String(name.prefix(24))
    }
}

extension Result where Failure == LiveError {
    var problem: LiveError? { if case .failure(let e) = self { e } else { nil } }
}
