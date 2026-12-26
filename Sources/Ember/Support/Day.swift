import Foundation

enum Day {
    static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent  // follows a time-zone change without relaunching
        return f
    }()
    static func string(_ d: Date) -> String { fmt.string(from: d) }
    static func date(_ s: String) -> Date? { fmt.date(from: s) }
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let isoPlain = ISO8601DateFormatter()
    static func parse(_ s: String) -> Date? { utc(s) ?? iso.date(from: s) ?? isoPlain.date(from: s) }

    /// "2026-05-01T10:00:00Z", with or without milliseconds: what the logs use. The formatters took
    /// most of a first scan. Anything else, or any invalid date, returns nil and is left to them.
    static func utc(_ s: String) -> Date? {
        let u = Array(s.utf8)
        guard u.count == 20 || u.count == 24, u.last == UInt8(ascii: "Z") else { return nil }
        for (i, c) in zip([4, 7, 10, 13, 16], "--T::".utf8) where u[i] != c { return nil }
        if u.count == 24, u[19] != UInt8(ascii: ".") { return nil }
        func number(_ from: Int, _ count: Int) -> Int? {
            var n = 0
            for c in u[from..<from + count] {
                guard c >= 48, c <= 57 else { return nil }
                n = n * 10 + Int(c) - 48
            }
            return n
        }
        guard let y = number(0, 4), let m = number(5, 2), let d = number(8, 2),
              let h = number(11, 2), let min = number(14, 2), let sec = number(17, 2),
              let ms = u.count == 24 ? number(20, 3) : 0,
              y >= 1970, (1...12).contains(m), d >= 1, h < 24, min < 60, sec < 60 else { return nil }
        let leap = y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard d <= lengths[m - 1] else { return nil }
        let before = y - 1
        // Split in typed steps: one long expression is too slow to type-check for some compilers.
        let yearDays: Int = before * 365 + before / 4 - before / 100 + before / 400 - 719_162  // up to 1970-01-01
        let monthDays: Int = lengths[..<(m - 1)].reduce(0, +)
        let days: Int = yearDays + monthDays + d - 1
        let seconds: Int = days * 86400 + h * 3600 + min * 60 + sec
        let millis: Int = seconds * 1000 + ms
        return Date(timeIntervalSince1970: Double(millis) / 1000)
    }
}

extension Calendar {
    func startOfMonth(_ d: Date) -> Date { date(from: dateComponents([.year, .month], from: d)) ?? d }
}
