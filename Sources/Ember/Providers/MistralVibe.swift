import Foundation

/// Mistral Vibe, the app and the command line. Each conversation has a folder with its running total (`meta.json`)
/// and, in recent versions, a journal of its requests. Vibe drops old journals and keeps the total.
struct MistralVibe: UsageProvider {
    let id = "mistral"
    let name = "Mistral Vibe"
    let symbol = "wind"
    let keepsHistory = true
    static let root = "~/.vibe/logs/session"
    var paths: [String] { [Self.root + "/**/meta.json", Self.root + "/unified/*/journal/*.jsonl"] }
    func installed() -> Bool { exists("~/.vibe") || exists("/Applications/Vibe.app") }

    func scan(cache: FileCache) -> ScanOutput { scan(cache: cache, root: expand(Self.root)) }

    func scan(cache: FileCache, root: String) -> ScanOutput {
        var out = ScanOutput()
        let found = files(under: root, exts: ["meta.json", ".jsonl"])
        let metas = found[0].filter { $0.hasSuffix("/meta.json") }
        let journals = found[1].filter { $0.contains("/journal/") }
        cache.prune(keeping: Set(metas + journals), prefix: root, provider: id)
        var unread = 0
        for f in metas {
            let (es, ok) = cache.read(f) { FileManager.default.contents(atPath: f).flatMap { Self.parse(meta: $0, path: f) } }
            out.entries += es
            if !ok { unread += 1 }
        }
        for f in journals {
            out.entries += cache.appendedEntries(for: f, parse: { Self.parse(journal: $0, path: f) }, merge: ClaudeCode.merge)
        }
        out.warning = unreadWarning(unread)
        out.entries = Self.settle(cache.includingHistory(out.entries, provider: id))
        out.notes = SessionTitle.take(from: &out.entries)
        return out
    }

    private static let totalPrefix = "mistral|total|"

    /// Turns each conversation's total into what its known requests do not explain, so nothing counts twice.
    /// The date of that part is unknown: it goes to the start of the conversation.
    static func settle(_ entries: [Entry]) -> [Entry] {
        var known: [String: Entry.Step] = [:]
        for e in entries where !e.key.hasPrefix(totalPrefix) {
            guard let s = e.session else { continue }
            known[s, default: .init()].input += e.input
            known[s, default: .init()].output += e.output
            known[s, default: .init()].cacheRead += e.cacheRead
            known[s, default: .init()].cacheWrite += e.cacheWrite
        }
        return entries.compactMap { e in
            guard e.key.hasPrefix(totalPrefix), let k = e.session.flatMap({ known[$0] }) else { return e }
            var rest = e
            // Cache writes are missing from the total, where they count as plain input.
            rest.input = max(0, e.input - k.input - k.cacheWrite)
            rest.output = max(0, e.output - k.output)
            rest.cacheRead = max(0, e.cacheRead - k.cacheRead)
            return rest.input + rest.output + rest.cacheRead > 0 ? rest : nil
        }
    }

    private struct Meta {
        var session: String, model: String, project: String, dir: String?
        init(_ d: [String: Any], path: String) {
            let folder = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            session = (d["session_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? folder
            let config = d["config"] as? [String: Any]
            model = [config?["model_name"], config?["active_model"]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? "mistral"
            let places = [(d["environment"] as? [String: Any])?["working_directory"], d["origin_directory"]]
            dir = places.compactMap { $0 as? String }.first { $0.hasPrefix("/") }
            project = dir.map(shortProject) ?? "Vibe"
        }
    }

    /// Nil when `meta` is not valid JSON, for example while Vibe is writing it.
    /// Older versions keep the total in `stats`. The tokens read from the cache are part of the input.
    static func parse(meta data: Data, path: String) -> [Entry]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        guard let d = root as? [String: Any] else { return [] }
        let m = Meta(d, path: path)
        var found: [Entry] = []
        if let title = d["title"] as? String, !title.isEmpty {
            found.append(SessionTitle.entry(title, session: m.session, auto: d["title_source"] as? String != "manual"))
        }
        let usage = d["token_usage"] as? [String: Any], stats = d["stats"] as? [String: Any]
        let input = int(usage?["input_tokens"] ?? stats?["session_prompt_tokens"])
        let output = int(usage?["output_tokens"] ?? stats?["session_completion_tokens"])
        let cached = min(input, int(usage?["cached_input_tokens"] ?? stats?["session_cached_tokens"]))
        guard input + output > 0, let start = (d["start_time"] as? String).flatMap(Day.parse) else { return found }
        found.append(Entry(key: totalPrefix + m.session, ts: start.timeIntervalSince1970, model: m.model, project: m.project,
                           input: input - cached, output: output, cacheRead: cached, cacheWrite: 0,
                           session: m.session, dir: m.dir))
        return found
    }

    /// The journal names neither the model nor the folder: both come from the `meta.json` next to it.
    static func parse(journal: Data, path: String) -> [Entry] {
        let folder = ((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent
        let metaPath = folder + "/meta.json"
        let d = FileManager.default.contents(atPath: metaPath)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let m = Meta(d, path: metaPath)
        var found: [Entry] = []
        forEachLine(in: journal) { line in
            guard line.contains("\"completion_succeeded\""), let d = json(line),
                let input = (d["payload"] as? [String: Any])?["input"] as? [String: Any],
                let command = input["command"] as? [String: Any], command["type"] as? String == "completion_succeeded",
                let action = command["action_id"] as? String,
                let u = (command["result"] as? [String: Any])?["usage"] as? [String: Any],
                let ms = (input["determinism"] as? [String: Any])?["time_unix_ms"] as? NSNumber
            else { return }
            let sent = int(u["input_tokens"]), cached = int(u["cached_input_tokens"]), written = int(u["cache_write_tokens"])
            found.append(Entry(
                key: "mistral|\(m.session)|\(action)", ts: ms.doubleValue / 1000, model: m.model, project: m.project,
                input: max(0, sent - cached - written), output: int(u["output_tokens"]),
                cacheRead: cached, cacheWrite: written, session: m.session, dir: m.dir, prompt: sent))
        }
        return ClaudeCode.merge([], found)
    }
}
