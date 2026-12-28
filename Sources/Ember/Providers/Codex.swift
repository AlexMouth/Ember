import Foundation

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
        let rollouts = files(under: "~/.codex/sessions", exts: [".jsonl.zst", ".jsonl"]).flatMap { $0 }
        cache.prune(keeping: Set(rollouts), prefix: expand("~/.codex/sessions"), provider: id)
        var unread: [String] = []
        var latestQuota: (Double, [QuotaWindow])?
        for f in rollouts {
            let (es, ok) = Self.entries(of: f, cache: cache)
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

    /// The usage of a rollout. A `.jsonl` grows while Codex works: only what was added is read.
    /// A `.zst` never changes again: it is decompressed as a stream, once. `ok` is false when it cannot be read.
    static func entries(of path: String, cache: FileCache) -> (entries: [Entry], ok: Bool) {
        guard path.hasSuffix(".zst") else {
            return cache.resumedEntries(for: path) { resume(lines: $0, unfinished: $1, before: $2, path: path) }
        }
        return cache.read(path) {
            guard let z = zstd else { return nil }
            var reader = Reader(path: path)
            return streamLines(z, ["-dc", path], { reader.read($0) }) ? reader.result : nil
        }
    }

    /// Reads new lines after those of `before`. The state left out the unfinished line, so its entries go first.
    static func resume(lines: Data, unfinished: Data, before: (entries: [Entry], state: Data)?, path: String)
        -> (entries: [Entry], state: Data?) {
        var reader = Reader(path: path)
        if let before {
            // Same version of the cache, so this only fails on a damaged file: nil makes the next change read it in full.
            guard let state = try? JSONDecoder().decode(State.self, from: before.state), state.count <= before.entries.count
            else { return (before.entries, nil) }
            reader = Reader(path: path, state: state, entries: Array(before.entries.prefix(state.count)))
        }
        RawLine.each(in: lines) { reader.read($0) }
        let state = try? JSONEncoder().encode(reader.state)
        RawLine.each(in: unfinished) { reader.read($0) }
        return (reader.result, state)
    }

    /// Running totals of a session.
    private struct Total: Codable, Equatable {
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

    /// What the lines read so far say about the next ones.
    private struct State: Codable {
        var cwd: String?
        var model: String?
        var ts = 0.0
        var fast = false  // the service tier stays until changed
        var total: Total?
        var quota: Entry?
        /// Entries made so far: they come first among those of the file.
        var count = 0
    }

    /// One entry each time the running total changes, so a session counts on the right days and models.
    static func parse<S: Sequence>(lines: S, path: String) -> [Entry] where S.Element == Substring {
        var reader = Reader(path: path)
        for line in lines { reader.read(line) }
        return reader.result
    }

    /// Reads a rollout line by line, from its start or from where `state` left it.
    private struct Reader {
        private let id: String, path: String
        private(set) var state: State
        private var es: [Entry]

        init(path: String, state: State = State(), entries: [Entry] = []) {
            id = Codex.sessionID(path)
            self.path = path
            self.state = state
            es = entries
        }

        /// The usage, then the last quota.
        var result: [Entry] {
            var all = es
            let cwd = state.cwd ?? "", project = shortProject(cwd)
            for i in all.indices {
                all[i].project = project
                all[i].dir = cwd.isEmpty ? nil : cwd
            }
            if let quota = state.quota { all.append(quota) }
            return all
        }

        mutating func read(_ line: Substring) {
            guard line.contains("\"token_count\"") || line.contains("\"session_meta\"") || line.contains("\"turn_context\"")
                    || line.contains("\"thread_settings_applied\""), let d = json(line) else { return }
            take(d)
        }

        mutating func read(_ line: RawLine) {
            guard line.contains("\"token_count\"") || line.contains("\"session_meta\"") || line.contains("\"turn_context\"")
                    || line.contains("\"thread_settings_applied\""), let d = line.json else { return }
            take(d)
        }

        private mutating func take(_ d: [String: Any]) {
            if let t = d["timestamp"] as? String, let dt = Day.parse(t) { state.ts = dt.timeIntervalSince1970 }
            guard let p = d["payload"] as? [String: Any] else { return }
            // A forked session also holds the header of its parent, after its own.
            if d["type"] as? String == "session_meta", state.cwd == nil { state.cwd = p["cwd"] as? String }
            if d["type"] as? String == "turn_context", let m = p["model"] as? String {
                if state.model == nil { for i in es.indices { es[i].model = m } }
                state.model = m
            }
            if p["type"] as? String == "thread_settings_applied", let s = p["thread_settings"] as? [String: Any] {
                // Codex sends its fast mode as the "priority" tier; a missing tier means the usual one.
                state.fast = ["priority", "fast"].contains(s["service_tier"] as? String ?? "")
            }
            guard p["type"] as? String == "token_count" else { return }
            if let info = p["info"] as? [String: Any], let new = (info["total_token_usage"] as? [String: Any]).map(Total.init),
               new != state.total {
                // After a reset, only the last request is known to be new.
                let last = (info["last_token_usage"] as? [String: Any]).map(Total.init)
                let used = state.total.map { new.since($0) ?? last ?? new } ?? new
                state.total = new
                // Its input counts the whole prompt, cache included. Known only when one request was made since.
                es.append(Entry(
                    key: "codex|\(id)|\(es.count)", ts: state.ts, model: state.model ?? "gpt-5", project: "",
                    input: max(0, used.input - used.cached), output: used.output,
                    cacheRead: used.cached, cacheWrite: used.cacheWrite,
                    prompt: used == last ? used.input : nil, fast: state.fast ? true : nil))
                state.count = es.count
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
                    state.quota = Entry(key: "quota|" + path, ts: state.ts, model: Codex.encodeQuota(w), project: "",
                                  input: 0, output: 0, cacheRead: 0, cacheWrite: 0)
                }
            }
        }
    }
}
