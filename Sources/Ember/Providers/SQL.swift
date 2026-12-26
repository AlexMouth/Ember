import Foundation
import SQLite3

/// Minimal read-only SQLite wrapper.
enum SQL {
    typealias Query = (sql: String, row: (OpaquePointer) -> Void)

    /// Runs `queries` on `table`, all on the same state of the database. Returns false when any of them did not
    /// read every row: what `row` received is then incomplete. A database without `table` just holds no data.
    static func read(_ path: String, table: String, _ queries: [Query]) -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }  // SQLite allocates it even when opening fails
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else { return false }
        sqlite3_busy_timeout(db, 500)
        guard sqlite3_exec(db, "begin", nil, nil, nil) == SQLITE_OK else { return false }
        var found = false
        guard run(db, "select 1 from sqlite_master where name = '\(table)'", { _ in found = true }) else { return false }
        return !found || queries.allSatisfy { run(db, $0.sql, $0.row) }
    }

    private static func run(_ db: OpaquePointer, _ sql: String, _ row: (OpaquePointer) -> Void) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return false }
        defer { sqlite3_finalize(st) }
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: row(st)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    static func text(_ st: OpaquePointer, _ i: Int32) -> String {
        sqlite3_column_text(st, i).map { String(cString: $0) } ?? ""
    }
    static func int(_ st: OpaquePointer, _ i: Int32) -> Int { Int(sqlite3_column_int64(st, i)) }
}
