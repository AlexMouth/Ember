import Foundation

/// One observation of a quota window (percent used) at a point in time.
struct QuotaSample: Codable, Hashable, Sendable {
    var provider: String
    var label: String  // "5 h", "7 j", "30 j"
    var t: Double  // unix seconds
    var used: Double
    var resets: Double  // unix seconds
    var src: String

    var key: String { "\(provider)|\(label)|\(Int(t))" }
    /// Seconds a reading is kept.
    static let kept = 35 * 86_400.0
}

extension QuotaWindow {
    var windowMinutes: Int { QuotaMath.minutes(label) }
    /// The model a weekly window is limited to ("7 j Opus" → "Opus"), nil for a window shared by all models.
    var scope: String? {
        let p = label.split(separator: " ", maxSplits: 2)
        return p.count == 3 && p[1] == "j" ? String(p[2]) : nil
    }

    var title: String {
        switch label {
        case "5 h": tr("Session 5 h", "5 h session")
        case "7 j": tr("Hebdomadaire", "Weekly")
        default: scope.map { tr("Hebdomadaire · \($0)", "Weekly · \($0)") }
            ?? tr("Fenêtre \(label)", "\(label.replacingOccurrences(of: " j", with: " d")) window")
        }
    }
}

enum QuotaMath {
    /// 0 = normal, 1 = above 80 % used, 2 = above 95 % used.
    static func alertLevel(used: Double?) -> Int {
        guard let u = used else { return 0 }
        return u >= 95 ? 2 : u >= 80 ? 1 : 0
    }

    static func minutes(_ label: String) -> Int {
        let p = label.split(separator: " ")
        // "7 j Opus": a window limited to one model has the same length as "7 j".
        guard p.count >= 2, let n = Int(p[0]) else { return 0 }
        return p[1] == "h" ? n * 60 : n * 1440
    }
    static func label(minutes m: Int) -> String { m >= 1440 ? "\(m / 1440) j" : "\(m / 60) h" }

    /// Two reset times this close (seconds) belong to the same window: each reading gives a slightly different one.
    static let resetTolerance = 600.0

    /// When time alone will next change what is shown: a window ends or a reading becomes old.
    static func nextChange(_ infos: [QuotaInfo], estimate: SessionEstimate?, now: Date) -> Date? {
        (infos.flatMap { [$0.q.resetsAt, $0.staleAt] } + [estimate?.resetsAt])
            .compactMap { $0 }.filter { $0 >= now }.min()
    }
}
