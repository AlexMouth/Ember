import Foundation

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
