import Foundation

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
