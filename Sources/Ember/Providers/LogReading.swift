import Foundation

func files(under dir: String, ext: String) -> [String] {
    let root = expand(dir)
    guard let en = FileManager.default.enumerator(atPath: root) else { return [] }
    var out: [String] = []
    for case let f as String in en where f.hasSuffix(ext) { out.append(root + "/" + f) }
    return out
}

/// Returns false when the file cannot be read.
@discardableResult
func readLines(_ path: String, _ body: (Substring) -> Void) -> Bool {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return false }
    forEachLine(in: data, body)
    return true
}

/// Calls `body` for every non-empty LF-separated line of `data`.
func forEachLine(in data: Data, _ body: (Substring) -> Void) {
    var start = data.startIndex
    while start < data.endIndex {
        let end = data[start...].firstIndex(of: 0x0A) ?? data.endIndex
        if end > start { body(Substring(String(decoding: data[start..<end], as: UTF8.self))) }
        start = end < data.endIndex ? data.index(after: end) : end
    }
}

/// A line of a log still as bytes: logs hold hundreds of megabytes, and most lines are dropped after a quick search.
struct RawLine {
    let bytes: UnsafeRawBufferPointer

    /// `body` must not keep the line, which is only valid during the call.
    static func each(in data: Data, _ body: (RawLine) -> Void) {
        data.withUnsafeBytes { all in
            guard let base = all.baseAddress else { return }
            var start = 0
            while start < all.count {
                let end = memchr(base + start, 0x0A, all.count - start).map { UnsafeRawPointer($0) - base } ?? all.count
                if end > start { autoreleasepool { body(RawLine(bytes: UnsafeRawBufferPointer(start: base + start, count: end - start))) } }
                start = end + 1
            }
        }
    }

    func contains(_ text: StaticString) -> Bool {
        memmem(bytes.baseAddress!, bytes.count, text.utf8Start, text.utf8CodeUnitCount) != nil
    }

    var json: [String: Any]? {
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes.baseAddress!), count: bytes.count, deallocator: .none)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Streams the stdout of a process line by line, without holding the whole output in memory.
@discardableResult
func streamLines(_ exe: String, _ args: [String], _ body: (Substring) -> Void) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    let h = pipe.fileHandleForReading
    var pending = Data()
    while true {
        let chunk = h.availableData
        if chunk.isEmpty { break }
        pending.append(chunk)
        guard let last = pending.lastIndex(of: 0x0A) else { continue }
        forEachLine(in: pending[pending.startIndex...last], body)
        pending = Data(pending[pending.index(after: last)...])
    }
    if !pending.isEmpty { forEachLine(in: pending, body) }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

func json(_ line: Substring) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
}

func int(_ v: Any?) -> Int {
    if let i = v as? Int { return i }
    if let d = v as? Double { return Int(d) }
    return 0
}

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
