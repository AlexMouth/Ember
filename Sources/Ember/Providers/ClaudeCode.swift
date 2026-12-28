import Foundation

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
            if UUID(uuidString: session) != nil, let dir = SessionResume.folder(log: f, dirs: Self.dirs(es)), exists(dir) {
                folders[session] = dir
            }
        }
        out.entries = cache.includingHistory(out.entries, provider: id)
        out.notes = SessionTitle.take(from: &out.entries)
        SessionMarks.take(from: &out.entries, into: &out.notes)
        for (session, dir) in folders { out.notes[session, default: SessionNote()].folder = dir }
        return out
    }

    /// The folders of a log. Messages in a row nearly always share theirs: it is looked up only when it changes.
    private static func dirs(_ entries: [Entry]) -> Set<String> {
        var out = Set<String>(), last: String?
        for e in entries where e.dir != last {
            last = e.dir
            if let last { out.insert(last) }
        }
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
        return (Array(best.values) + extra.values).sorted(by: Entry.inTime)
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
        var all: [Entry] = [], at: [String: Int] = [:]
        all.reserveCapacity(old.count + new.count); at.reserveCapacity(old.count + new.count)
        for e in old {
            if let i = at[e.key] { if e.output > all[i].output { all[i] = e } } else { at[e.key] = all.count; all.append(e) }
        }
        for e in new {
            if let i = at[e.key] {
                all[i] = e.key.hasPrefix(SessionMarks.tool) ? SessionMarks.joined(all[i], e) : latest(e, after: all[i])
            } else { at[e.key] = all.count; all.append(e) }
        }
        return all.sorted(by: Entry.inTime)  // nearly in order already: almost free, and so is every later sort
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
