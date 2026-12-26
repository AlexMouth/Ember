import Foundation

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
