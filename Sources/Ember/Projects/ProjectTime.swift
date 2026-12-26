import Foundation

/// Time spent on each project with an AI, from the moments its conversations were active.
enum ProjectTime {
    /// The moments of a conversation, by project, as "start, end, start, end…", oldest first.
    /// A conversation can move from one folder to another: the time between two messages goes to the project of
    /// the second, as its cost does. Gaps of `SessionInfo.pause` or more are breaks and are left out.
    static func spells(_ messages: [(ts: Double, project: String)]) -> [String: [Double]] {
        let m = messages.sorted { $0.ts < $1.ts }
        var out: [String: [Double]] = [:]
        for (a, b) in zip(m, m.dropFirst()) where b.ts > a.ts && b.ts - a.ts < SessionInfo.pause {
            if out[b.project]?.last == a.ts {
                out[b.project]![out[b.project]!.count - 1] = b.ts
            } else {
                out[b.project, default: []] += [a.ts, b.ts]
            }
        }
        return out
    }

    /// Seconds spent per project over the period of `filter`, for its AI. Two conversations at the same time
    /// count once. The project and the model of the filter are ignored: a conversation can use several models.
    static func byProject(_ sessions: [SessionInfo], _ filter: UsageFilter) -> [String: TimeInterval] {
        let from = filter.from.flatMap(Day.date)?.timeIntervalSince1970 ?? -.infinity
        let end = filter.to.flatMap(Day.date).flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }?.timeIntervalSince1970 ?? .infinity
        var found: [String: [(start: Double, end: Double)]] = [:]
        for s in sessions where filter.provider == nil || s.provider == filter.provider {
            for (project, spells) in s.spells ?? [:] {
                for i in stride(from: 0, to: spells.count - 1, by: 2) {
                    let a = max(spells[i], from), b = min(spells[i + 1], end)
                    if b > a { found[project, default: []].append((a, b)) }
                }
            }
        }
        return found.mapValues(union)
    }

    /// Length covered by the moments, the parts they share counted once.
    static func union(_ moments: [(start: Double, end: Double)]) -> TimeInterval {
        var total = 0.0, reached = -Double.infinity
        for m in moments.sorted(by: { $0.start < $1.start }) where m.end > reached {
            total += m.end - max(m.start, reached)
            reached = m.end
        }
        return total
    }
}
