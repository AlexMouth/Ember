import Foundation

/// Says what could not be read, nil when everything was.
func unreadWarning(_ logs: Int, database: Bool = true) -> String? {
    var what: [String] = []
    if logs > 0 { what.append(logs > 1 ? tr("\(logs) journaux", "\(logs) logs") : tr("Un journal", "One log")) }
    if !database { what.append(what.isEmpty ? tr("La base locale", "The local database") : tr("la base locale", "the local database")) }
    guard !what.isEmpty else { return nil }
    return what.joined(separator: tr(" et ", " and ")) + tr(" : lecture impossible pour le moment. ", ": can't be read for now. ")
        + tr("Ember garde les données déjà lues et réessaie à chaque actualisation.",
             "Ember keeps what it already read and tries again on every refresh.")
}

// MARK: - Claude Code

struct ClaudeCode: UsageProvider {
    let id = "claude"
    let name = "Claude Code"
    let symbol = "sparkle"
    let keepsHistory = true
    var paths: [String] { ["~/.claude/projects/**/*.jsonl", "~/.config/claude/projects/**/*.jsonl"] }
    func installed() -> Bool { exists("~/.claude") || exists("~/.config/claude") }

    func scan(cache: FileCache) -> ScanOutput {
        var out = ScanOutput()
        var seen = Set<String>()
        var folders: [String: String] = [:]
        let roots = ["~/.claude/projects", "~/.config/claude/projects"]
        let all = roots.flatMap { files(under: $0, ext: ".jsonl") }
        let keep = Set(all)
        for r in roots { cache.prune(keeping: keep, prefix: expand(r), provider: id) }
        for f in all {
            let session = ((f as NSString).lastPathComponent as NSString).deletingPathExtension
            let es = cache.appendedEntries(for: f, parse: { Self.parse(data: $0, titlesOf: session) }, merge: Self.merge)
            for e in es where seen.insert(e.key).inserted { out.entries.append(e) }
            // Only a log that is still there can be reopened, and from a folder that still exists.
            if UUID(uuidString: session) != nil, let dir = SessionResume.folder(log: f, dirs: Set(es.compactMap(\.dir))), exists(dir) {
                folders[session] = dir
            }
        }
        out.entries = cache.includingHistory(out.entries, provider: id)
        out.notes = SessionTitle.take(from: &out.entries)
        SessionMarks.take(from: &out.entries, into: &out.notes)
        for (session, dir) in folders { out.notes[session, default: SessionNote()].folder = dir }
        return out
    }

    /// Parses a chunk of a session log; only lines that can carry usage are kept in memory.
    /// Titles are kept too, for the conversation `titlesOf`: a log copied from another one also holds its titles.
    /// So are its automatic summaries, and the size of what its tools exchanged.
    static func parse(data: Data, titlesOf session: String? = nil) -> [Entry] {
        var best: [String: Entry] = [:], extra: [String: Entry] = [:]
        RawLine.each(in: data) { line in
            if let session, let t = title(line, of: session) { extra[t.key] = t; return }  // renamed: the last one wins
            let usage = line.contains("\"usage\"")
            let summary = !usage && line.contains("\"compact_boundary\"")
            guard usage || summary || line.contains("\"tool_result\""), let d = line.json else { return }
            if summary, let session, let s = SessionMarks.summaryEntry(d, session: session) { extra[s.key] = s; return }
            if usage, let e = message(d) { best[e.key] = latest(e, after: best[e.key]) }
            for t in SessionMarks.toolEntries(d) { extra[t.key] = extra[t.key].map { SessionMarks.joined($0, t) } ?? t }
        }
        return Array(best.values) + extra.values
    }

    /// The title a line gives to `session`: chosen by hand or by the app (`custom-title`), or by Claude (`ai-title`).
    private static func title(_ line: RawLine, of session: String) -> Entry? {
        guard line.bytes.count < 4096, line.contains("-title\""), let d = line.json, d["sessionId"] as? String == session else { return nil }
        switch d["type"] as? String {
        case "custom-title": return SessionTitle.entry(d["customTitle"] as? String ?? "", session: session, auto: false)
        case "ai-title": return SessionTitle.entry(d["aiTitle"] as? String ?? "", session: session, auto: true)
        default: return nil
        }
    }

    /// Merges entries parsed from newly appended lines into the cached ones, with the same rule as `parse`:
    /// for a message written several times, the later write wins unless it reports fewer output tokens.
    static func merge(_ old: [Entry], _ new: [Entry]) -> [Entry] {
        var best = Dictionary(old.map { ($0.key, $0) }) { a, b in a.output >= b.output ? a : b }
        for e in new {
            best[e.key] = e.key.hasPrefix(SessionMarks.tool) ? best[e.key].map { SessionMarks.joined($0, e) } ?? e : latest(e, after: best[e.key])
        }
        return Array(best.values)
    }

    /// Streaming writes the same message several times; the last has final counts. The speed is that of the
    /// whole request, but some copies may leave it out.
    private static func latest(_ e: Entry, after old: Entry?) -> Entry {
        guard let old else { return e }
        var kept = old.output > e.output ? old : e
        kept.fast = old.fast ?? e.fast
        kept.searches = [old.searches, e.searches].compactMap { $0 }.max()
        kept.region = old.region ?? e.region
        return kept
    }

    static func parse<S: Sequence>(lines: S) -> [Entry] where S.Element == Substring {
        var best: [String: Entry] = [:]
        for line in lines {
            // Cheap pre-filter: only assistant lines carry usage.
            guard line.contains("\"usage\""), let d = json(line), let e = message(d) else { continue }
            best[e.key] = latest(e, after: best[e.key])
        }
        return Array(best.values)
    }

    /// The usage of one answer.
    private static func message(_ d: [String: Any]) -> Entry? {
        guard d["type"] as? String == "assistant",
                let msg = d["message"] as? [String: Any],
                let u = msg["usage"] as? [String: Any],
                let model = msg["model"] as? String, model != "<synthetic>",
                let tsText = d["timestamp"] as? String, let ts = Day.parse(tsText)
        else { return nil }
        let key = (msg["id"] as? String ?? "") + "|" + (d["requestId"] as? String ?? d["uuid"] as? String ?? "")
        let cacheWrite = int(u["cache_creation_input_tokens"])
        let oneHour = (u["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"]
        let cwd = d["cwd"] as? String ?? ""
        let input = int(u["input_tokens"]), cacheRead = int(u["cache_read_input_tokens"])
        // With several iterations, these counts add up several prompts: each one is kept.
        let iterations = (u["iterations"] as? [[String: Any]]) ?? []
        let single = iterations.count <= 1
        let steps = single ? nil : iterations.map { s in
            let write = int(s["cache_creation_input_tokens"])
            return Entry.Step(input: int(s["input_tokens"]), output: int(s["output_tokens"]),
                              cacheRead: int(s["cache_read_input_tokens"]), cacheWrite: write,
                              cacheWrite1h: min(write, int((s["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])))
        }
        let searches = int((u["server_tool_use"] as? [String: Any])?["web_search_requests"])
        return Entry(
            key: key, ts: ts.timeIntervalSince1970, model: model, project: shortProject(cwd),
            input: input, output: int(u["output_tokens"]), cacheRead: cacheRead, cacheWrite: cacheWrite,
            session: d["sessionId"] as? String, cacheWrite1h: oneHour.map { min(int($0), cacheWrite) },
            dir: cwd.isEmpty ? nil : cwd, prompt: single ? input + cacheRead + cacheWrite : nil,
            fast: u["speed"] as? String == "fast" ? true : nil, searches: searches > 0 ? searches : nil,
            region: u["inference_geo"] as? String == "us" ? "us" : nil, steps: steps,
            agent: SessionMarks.agent(d))
    }
}

// MARK: - Codex (rollouts are .jsonl.zst; falls back to the thread table)

struct Codex: UsageProvider {
    let id = "codex"
    let name = "Codex"
    let symbol = "chevron.left.forwardslash.chevron.right"
    let keepsHistory = true
    var paths: [String] { ["~/.codex/sessions/**/*.jsonl(.zst)", "~/.codex/state_5.sqlite"] }
    func installed() -> Bool { exists("~/.codex") }

    static var zstd: String? {
        ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func scan(cache: FileCache) -> ScanOutput {
        var out = ScanOutput()
        let rollouts = files(under: "~/.codex/sessions", ext: ".jsonl.zst") + files(under: "~/.codex/sessions", ext: ".jsonl")
        cache.prune(keeping: Set(rollouts), prefix: expand("~/.codex/sessions"), provider: id)
        var unread: [String] = []
        var latestQuota: (Double, [QuotaWindow])?
        for f in rollouts {
            let (es, ok) = cache.read(f) { parse(f) }
            if !ok { unread.append(f) }
            out.entries += es
            // Quota snapshots are cached as a pseudo-entry in the same file cache.
            if let q = es.first(where: { $0.key.hasPrefix("quota|") }), latestQuota == nil || q.ts > latestQuota!.0 {
                latestQuota = (q.ts, Codex.decodeQuota(q.model, ts: q.ts))
            }
            for q in es where q.key.hasPrefix("quota|") {
                for w in Codex.decodeQuota(q.model, ts: q.ts) {
                    guard let r = w.resetsAt else { continue }
                    out.quotaSamples.append(QuotaSample(provider: "codex", label: w.label, t: q.ts, used: w.usedPercent,
                                                        resets: r.timeIntervalSince1970, src: "journal local"))
                }
            }
        }
        out.entries.removeAll { $0.key.hasPrefix("quota|") }
        if let q = latestQuota, Date().timeIntervalSince1970 - q.0 < 14 * 86400 { out.quotas = q.1 }

        let state = expand("~/.codex/state_5.sqlite")
        let db = cache.readDatabase(state) { Codex.totals(state).map { $0 + Codex.titles(state) } }
        out.entries = cache.includingHistory(out.entries + db.entries, provider: id)
        out.notes = SessionTitle.take(from: &out.entries)
        out.entries = Codex.mostDetailed(out.entries)
            .map { var e = $0; e.session = Codex.session(e.key); return e }
        out.warning = Codex.warning(unread: unread, database: db.ok, zstd: Codex.zstd != nil)
        return out
    }

    /// Stored total of each thread, with a blended rate. Only counts for sessions whose rollout was never read.
    static func totals(_ path: String) -> [Entry]? {
        var es: [Entry] = []
        let ok = SQL.read(path, table: "threads", [
            ("select id, model, cwd, tokens_used, updated_at from threads where tokens_used > 0", { st in
                let model = SQL.text(st, 1), cwd = SQL.text(st, 2), total = Double(SQL.int(st, 3))
                es.append(Entry(
                    key: "codex|" + SQL.text(st, 0), ts: Double(SQL.int(st, 4)), model: model.isEmpty ? "gpt-5" : model,
                    project: shortProject(cwd), input: Int(total * 0.85), output: Int(total * 0.15),
                    cacheRead: 0, cacheWrite: 0, estimated: true, dir: cwd.isEmpty ? nil : cwd))
            }),
        ])
        return ok ? es : nil
    }

    /// The name of each thread, or else its title, often the start of the first message. Older versions have no name.
    static func titles(_ path: String) -> [Entry] {
        for columns in ["id, name, title", "id, '', title"] {
            var es: [Entry] = []
            if SQL.read(path, table: "threads", [("select \(columns) from threads", { st in
                let name = SQL.text(st, 1)
                es.append(SessionTitle.entry(name.isEmpty ? SQL.text(st, 2) : name, session: SQL.text(st, 0), auto: name.isEmpty))
            })]) { return es }
        }
        return []
    }

    /// Keeps one version of each session: its usage event by event (`codex|<id>|<n>`) when known, otherwise
    /// its total (`codex|<id>`), which is estimated or comes from a log deleted before events were read.
    static func mostDetailed(_ entries: [Entry]) -> [Entry] {
        let split = entries.map { $0.key.split(separator: "|") }
        let detailed = Set(split.filter { $0.count > 2 }.map { $0[1] })
        return zip(entries, split).filter { $1.count != 2 || !detailed.contains($1[1]) }.map(\.0)
    }

    /// The thread a key belongs to: `codex|<id>` or `codex|<id>|<n>`.
    static func session(_ key: String) -> String? {
        let p = key.split(separator: "|")
        return p.count >= 2 ? String(p[1]) : nil
    }

    static func warning(unread: [String], database: Bool, zstd: Bool) -> String? {
        let compressed = zstd ? 0 : unread.filter { $0.hasSuffix(".zst") }.count
        var parts: [String] = []
        if compressed > 0 {
            parts.append(tr("\(compressed) session\(compressed > 1 ? "s" : "") compressée\(compressed > 1 ? "s" : "") à lire : "
                + "installe zstd (brew install zstd). En attendant, Ember estime leur usage si Codex a enregistré leur total.",
                "\(compressed) compressed session\(compressed > 1 ? "s" : "") to read: "
                + "install zstd (brew install zstd). Until then, Ember estimates their usage if Codex saved their total."))
        }
        if let w = unreadWarning(unread.count - compressed, database: database) { parts.append(w) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func sessionID(_ path: String) -> String {
        let n = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let base = n.hasSuffix(".jsonl") ? String(n.dropLast(6)) : n
        // rollout-YYYY-MM-DDTHH-MM-SS-<uuid>
        return String(base.suffix(36))
    }

    static func encodeQuota(_ w: [(String, Double, Double?)]) -> String {
        w.map { "\($0.0),\($0.1),\($0.2 ?? 0)" }.joined(separator: ";")
    }
    static func decodeQuota(_ s: String, ts: Double) -> [QuotaWindow] {
        s.split(separator: ";").compactMap { part in
            let p = part.split(separator: ",")
            guard p.count == 3, let used = Double(p[1]), let reset = Double(p[2]) else { return nil }
            return QuotaWindow(provider: "codex", label: String(p[0]), usedPercent: used,
                               resetsAt: reset > 0 ? Date(timeIntervalSince1970: reset) : nil, source: "journal local")
        }
    }

    /// Feeds each line of a rollout to `body`; .zst files are decompressed as a stream.
    private func eachRolloutLine(_ path: String, _ body: (Substring) -> Void) -> Bool {
        if path.hasSuffix(".zst") {
            guard let z = Codex.zstd else { return false }
            return streamLines(z, ["-dc", path], body)
        }
        return readLines(path, body)
    }

    /// Nil when the file cannot be read.
    private func parse(_ path: String) -> [Entry]? {
        var lines: [Substring] = []
        // Only lines that can matter are kept, so memory stays small even for long sessions.
        guard eachRolloutLine(path, { line in
            if line.contains("\"token_count\"") || line.contains("\"session_meta\"") || line.contains("\"turn_context\"")
                || line.contains("\"thread_settings_applied\"") {
                lines.append(line)
            }
        }) else { return nil }
        return Codex.parse(lines: lines, path: path)
    }

    /// Running totals of a session.
    private struct Total: Equatable {
        var input = 0, cached = 0, cacheWrite = 0, output = 0

        init(_ d: [String: Any]) {
            input = int(d["input_tokens"])
            cached = int(d["cached_input_tokens"])
            cacheWrite = int(d["cache_write_input_tokens"])
            output = int(d["output_tokens"])
        }

        /// Usage since `old`, nil when a total went down.
        func since(_ old: Total) -> Total? {
            var d = self
            d.input -= old.input
            d.cached -= old.cached
            d.cacheWrite -= old.cacheWrite
            d.output -= old.output
            return min(d.input, d.cached, d.cacheWrite, d.output) < 0 ? nil : d
        }
    }

    /// One entry each time the running total changes, so a session counts on the right days and models.
    static func parse<S: Sequence>(lines: S, path: String) -> [Entry] where S.Element == Substring {
        let id = Codex.sessionID(path)
        var cwd: String?, model: String?, ts = 0.0
        var fast = false  // the service tier stays until changed
        var total: Total?
        var quota: Entry?
        var es: [Entry] = []
        for line in lines {
            let isTok = line.contains("\"token_count\"")
            let isMeta = line.contains("\"session_meta\"") || line.contains("\"turn_context\"")
                || line.contains("\"thread_settings_applied\"")
            guard isTok || isMeta, let d = json(line) else { continue }
            if let t = d["timestamp"] as? String, let dt = Day.parse(t) { ts = dt.timeIntervalSince1970 }
            guard let p = d["payload"] as? [String: Any] else { continue }
            // A forked session also holds the header of its parent, after its own.
            if d["type"] as? String == "session_meta", cwd == nil { cwd = p["cwd"] as? String }
            if d["type"] as? String == "turn_context", let m = p["model"] as? String {
                if model == nil { for i in es.indices { es[i].model = m } }
                model = m
            }
            if p["type"] as? String == "thread_settings_applied", let s = p["thread_settings"] as? [String: Any] {
                // Codex sends its fast mode as the "priority" tier; a missing tier means the usual one.
                fast = ["priority", "fast"].contains(s["service_tier"] as? String ?? "")
            }
            guard p["type"] as? String == "token_count" else { continue }
            if let info = p["info"] as? [String: Any], let new = (info["total_token_usage"] as? [String: Any]).map(Total.init),
               new != total {
                // After a reset, only the last request is known to be new.
                let last = (info["last_token_usage"] as? [String: Any]).map(Total.init)
                let used = total.map { new.since($0) ?? last ?? new } ?? new
                total = new
                // Its input counts the whole prompt, cache included. Known only when one request was made since.
                es.append(Entry(
                    key: "codex|\(id)|\(es.count)", ts: ts, model: model ?? "gpt-5", project: "",
                    input: max(0, used.input - used.cached), output: used.output,
                    cacheRead: used.cached, cacheWrite: used.cacheWrite,
                    prompt: used == last ? used.input : nil, fast: fast ? true : nil))
            }
            if let rl = p["rate_limits"] as? [String: Any] {
                var w: [(String, Double, Double?)] = []
                for k in ["primary", "secondary"] {
                    if let x = rl[k] as? [String: Any], let used = (x["used_percent"] as? Double) ?? (x["used_percent"] as? Int).map(Double.init) {
                        let mins = int(x["window_minutes"])
                        let label = mins >= 1440 ? "\(mins / 1440) j" : "\(mins / 60) h"
                        w.append((label, used, (x["resets_at"] as? Double)))
                    }
                }
                if !w.isEmpty {
                    quota = Entry(key: "quota|" + path, ts: ts, model: Codex.encodeQuota(w), project: "",
                                  input: 0, output: 0, cacheRead: 0, cacheWrite: 0)
                }
            }
        }
        for i in es.indices {
            es[i].project = shortProject(cwd ?? "")
            es[i].dir = cwd.flatMap { $0.isEmpty ? nil : $0 }
        }
        return es + [quota].compactMap { $0 }
    }
}

// MARK: - Gemini CLI

struct GeminiCLI: UsageProvider {
    let id = "gemini"
    let name = "Gemini CLI"
    let symbol = "diamond"
    let keepsHistory = true
    var paths: [String] { ["~/.gemini/tmp/*/chats/**/*.jsonl", "~/.gemini/tmp/*/chats/*.json"] }
    func installed() -> Bool { exists("~/.gemini") }

    func scan(cache: FileCache) -> ScanOutput {
        var out = ScanOutput()
        let chats = files(under: "~/.gemini/tmp", ext: ".json").filter { $0.contains("/chats/") }
        let logs = files(under: "~/.gemini/tmp", ext: ".jsonl").filter { $0.contains("/chats/") }
        cache.prune(keeping: Set(chats + logs), prefix: expand("~/.gemini/tmp"), provider: id)
        var unread = 0
        for f in chats {
            let (es, ok) = cache.read(f) { parse(f) }
            out.entries += es
            if !ok { unread += 1 }
        }
        for f in logs {
            out.entries += cache.appendedEntries(for: f, parse: {
                Self.parse(log: $0, path: f, dir: Self.projectRoot(f))
            }, merge: ClaudeCode.merge)
        }
        out.warning = unreadWarning(unread)
        // A chat resumed by a recent version is copied from its `.json` to a `.jsonl` with the same message
        // identifiers: each key is counted once here.
        out.entries = cache.includingHistory(out.entries, provider: id)
        return out
    }

    /// Nil when the file cannot be read.
    private func parse(_ path: String) -> [Entry]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return nil }
        return Self.parse(data: data, path: path, dir: Self.projectRoot(path))
    }

    /// Recent versions write the path of the project next to its `chats` folder.
    static func projectRoot(_ path: String) -> String? {
        guard let r = path.range(of: "/chats/") else { return nil }
        let text = try? String(contentsOfFile: path[..<r.lowerBound] + "/.project_root", encoding: .utf8)
        return text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    /// Nil when `data` is not valid JSON, for example while Gemini is writing it.
    static func parse(data: Data, path: String, dir: String? = nil) -> [Entry]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        guard let d = root as? [String: Any], let msgs = d["messages"] as? [[String: Any]] else { return [] }
        let proj = project(path, dir)
        let session = d["sessionId"] as? String ?? (path as NSString).lastPathComponent
        return msgs.enumerated().compactMap { i, m in
            // Stable across rescans even when a message has no id (a random key would double-count).
            entry(m, id: messageID(m) ?? "\(session)#\(i)@\(m["timestamp"] as? String ?? "")", project: proj, dir: dir,
                  session: session)
        }
    }

    /// Recent versions append one JSON object per line: a message (written again once its tokens are known),
    /// or a change to the chat. Messages that a change removes (`$rewindTo`, `$set`) still used their tokens.
    static func parse(log: Data, path: String, dir: String? = nil) -> [Entry] {
        let proj = project(path, dir)
        let session = logSession(path)
        var found: [Entry] = []
        forEachLine(in: log) { line in
            guard line.contains("\"tokens\""), let d = json(line), d["$patch"] == nil else { return }
            let lists = [d["messages"], (d["$set"] as? [String: Any])?["messages"]].compactMap { $0 as? [[String: Any]] }
            for m in [d] + lists.flatMap({ $0 }) {
                if let id = messageID(m), let e = entry(m, id: id, project: proj, dir: dir, session: session) { found.append(e) }
            }
        }
        return ClaudeCode.merge([], found)
    }

    /// The chat a log belongs to, from its first line: the same id as the `.json` it was resumed from.
    static func logSession(_ path: String) -> String {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        guard let h = FileHandle(forReadingAtPath: path) else { return name }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 4096)) ?? Data()
        let first = head.split(separator: UInt8(ascii: "\n"), maxSplits: 1).first.map { Data($0) } ?? Data()
        let d = (try? JSONSerialization.jsonObject(with: first)) as? [String: Any]
        return (d?["sessionId"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name
    }

    private static func messageID(_ m: [String: Any]) -> String? {
        (m["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func project(_ path: String, _ dir: String?) -> String {
        let folder = path.components(separatedBy: "/tmp/").last?.components(separatedBy: "/").first ?? ""
        return dir.map(shortProject) ?? (folder.count > 20 ? "gemini" : folder)
    }

    /// Google counts the cached tokens in `input`, but not the tool results sent back to the model (`tool`).
    /// It does not say whether those count towards the size of the prompt: they are left out of it.
    private static func entry(_ m: [String: Any], id: String, project: String, dir: String?, session: String?) -> Entry? {
        guard m["type"] as? String == "gemini", let t = m["tokens"] as? [String: Any],
            let ts = (m["timestamp"] as? String).flatMap(Day.parse)
        else { return nil }
        let cached = int(t["cached"])
        return Entry(
            key: "gemini|" + id, ts: ts.timeIntervalSince1970,
            model: m["model"] as? String ?? "gemini", project: project,
            input: max(0, int(t["input"]) - cached) + int(t["tool"]), output: int(t["output"]) + int(t["thoughts"]),
            cacheRead: cached, cacheWrite: 0, session: session, dir: dir, prompt: int(t["input"]))
    }
}

// MARK: - Kiro CLI (Amazon Q) — conversations only; credits are not stored locally

struct KiroCLI: UsageProvider {
    let id = "kiro"
    let name = "Kiro CLI"
    let symbol = "curlybraces"
    var paths: [String] { ["~/Library/Application Support/kiro-cli/data.sqlite3 (conversations)"] }
    func installed() -> Bool { exists("~/Library/Application Support/kiro-cli") || exists("/Applications/Kiro CLI.app") }

    func scan(cache: FileCache) -> ScanOutput {
        // Kiro bills in credits, not tokens, and keeps no token counts on disk.
        // Message counts are exposed so the provider shows activity instead of a false cost.
        let db = expand("~/Library/Application Support/kiro-cli/data.sqlite3")
        let (entries, ok) = cache.readDatabase(db) { Self.conversations(db) }
        return ScanOutput(entries: entries, warning: unreadWarning(0, database: ok))
    }

    static func conversations(_ path: String) -> [Entry]? {
        var es: [Entry] = []
        let ok = SQL.read(path, table: "conversations_v2", [
            ("select key, conversation_id, value, updated_at from conversations_v2", { st in
                let dir = SQL.text(st, 0), cid = SQL.text(st, 1), value = SQL.text(st, 2)
                guard turns(value) > 0 else { return }
                es.append(Entry(
                    key: "kiro|" + cid, ts: Double(SQL.int(st, 3)) / 1000, model: "kiro", project: shortProject(dir),
                    input: 0, output: 0, cacheRead: 0, cacheWrite: 0, estimated: true, dir: dir.isEmpty ? nil : dir))
            }),
        ])
        return ok ? es : nil
    }
}

extension KiroCLI {
    /// Number of user turns in a stored conversation. Parses the JSON (`history` is a list of
    /// `{user, assistant, …}` objects); falls back to a text count if the format changes.
    static func turns(_ value: String) -> Int {
        if let d = (try? JSONSerialization.jsonObject(with: Data(value.utf8))) as? [String: Any],
           let h = d["history"] as? [Any] {
            return h.reduce(0) { n, item in
                if let o = item as? [String: Any], o["user"] != nil { return n + 1 }
                if let pair = item as? [Any], pair.contains(where: { ($0 as? [String: Any])?["content"] != nil }) { return n + 1 }
                return n
            }
        }
        return max(0, value.components(separatedBy: "\"user\":{").count - 1)
    }
}

// MARK: - Cursor — conversations from the local state DB; token counts are estimated

struct CursorIDE: UsageProvider {
    let id = "cursor"
    let name = "Cursor"
    let symbol = "cursorarrow.rays"
    static let db = "~/Library/Application Support/Cursor/User/globalStorage/state.vscdb"
    var paths: [String] { [Self.db + " (conversations)"] }
    func installed() -> Bool { exists("/Applications/Cursor.app") || exists("~/.cursor") }

    func scan(cache: FileCache) -> ScanOutput {
        // Cursor bills server-side and stores tokenCount = 0 locally. Input comes from the
        // conversation's context size, output from the assistant text length (~4 chars/token).
        let path = expand(Self.db)
        let (entries, ok) = cache.readDatabase(path) { Self.conversations(path) }
        return ScanOutput(entries: entries, warning: unreadWarning(0, database: ok))
    }

    static func conversations(_ path: String) -> [Entry]? {
        var es: [Entry] = []
        var outChars: [String: Int] = [:]
        // A value that is not JSON would stop the whole query: it is read as empty.
        let rows = { (prefix: String) in
            "(select key, case when json_valid(value) then value end as value from cursorDiskKV where key like '\(prefix):%')"
        }
        let ok = SQL.read(path, table: "cursorDiskKV", [
            ("""
            select substr(key, 10, 36), sum(length(json_extract(value, '$.text')))
            from \(rows("bubbleId")) where json_extract(value, '$.type') = 2 group by 1
            """, { st in outChars[SQL.text(st, 0)] = SQL.int(st, 1) }),
            ("""
            select json_extract(value, '$.composerId'), json_extract(value, '$.modelConfig.modelName'),
                   json_extract(value, '$.contextTokensUsed'), coalesce(json_extract(value, '$.lastUpdatedAt'), json_extract(value, '$.createdAt'))
            from \(rows("composerData"))
            """, { st in
                let cid = SQL.text(st, 0)
                let ctx = SQL.int(st, 2), chars = outChars[cid] ?? 0
                guard !cid.isEmpty, cid != "empty-state-draft", ctx > 0 || chars > 0 else { return }
                let model = SQL.text(st, 1)
                es.append(Entry(
                    key: "cursor|" + cid, ts: Double(SQL.int(st, 3)) / 1000, model: model.isEmpty ? "cursor" : model,
                    project: "cursor", input: ctx, output: chars / 4, cacheRead: 0, cacheWrite: 0, estimated: true))
            }),
        ])
        return ok ? es : nil
    }
}

// MARK: - Providers with no usable local token data (detected only)

struct Detected: UsageProvider {
    let id: String
    let name: String
    let symbol: String
    let probes: [String]
    let reason: String
    /// Where it was found; before that, its first places only (the command-line ones are many).
    var paths: [String] {
        let found = probes.filter(exists)
        return found.isEmpty ? Array(probes.prefix(2)) : found
    }
    func installed() -> Bool { probes.contains(where: exists) }
    func scan(cache: FileCache) -> ScanOutput { ScanOutput() }
}
