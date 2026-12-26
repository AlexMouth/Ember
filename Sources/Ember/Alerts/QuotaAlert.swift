import Foundation

/// A quota notification to send.
struct QuotaAlert: Equatable {
    /// The raw value ends the identifier of the alert.
    enum Kind: String, CaseIterable {
        case low = "", full = "!", runOut = "~", back = "?"
    }

    /// The alerts the user wants. `threshold`: % left, 0 = off.
    struct Wanted {
        var threshold = 0, full = false, runOut = false, back = false
        var any: Bool { threshold > 0 || full || runOut || back }
    }

    /// Also how the alert is remembered: "<window id>@<reset, in minutes>", then the kind.
    /// `back` uses "<provider>|<label>" instead, as its window may be gone, and is remembered while it
    /// waits for the window to be available again.
    let id: String
    let q: QuotaWindow
    let kind: Kind
    /// When the quota should be used up (`runOut` only).
    var runsOutAt: Date?

    /// A quota back for longer than this is no longer news.
    static let backFor = 12 * 3600.0

    /// The alerts to send now, and the updated list of those sent or waiting. Each window alerts at most once
    /// of each kind.
    static func due(_ infos: [QuotaInfo], sent: [String], wanted: Wanted,
                    now: Date) -> (alerts: [QuotaAlert], sent: [String]) {
        let t = now.timeIntervalSince1970
        // Alerts are forgotten once their window is over, never before: a weekly one must outlive many 5 h ones.
        var sent = sent.filter {
            guard let p = parse($0) else { return false }
            return p.kind == .back ? wanted.back : p.reset + QuotaMath.resetTolerance > t
        }
        var alerts: [QuotaAlert] = []
        let open = infos.filter { ($0.q.resetsAt?.timeIntervalSince1970 ?? 0) > t }

        for id in sent {
            guard let p = parse(id), p.kind == .back, let q = p.backWindow else { continue }
            let same = open.first { $0.q.id == q.id }
            let sameReset = same.map { abs($0.end.timeIntervalSince1970 - p.reset) < QuotaMath.resetTolerance } ?? false
            // A point or two less is only rounding, not an early reset.
            if sameReset ? same!.remaining < 5 : same == nil && p.reset > t { continue }
            // Still blocked by another window, which says when it is over; or already told by this check; or too late.
            if open.contains(where: { $0.q.provider == q.provider && $0.isExhausted })
                || alerts.contains(where: { $0.q.provider == q.provider }) || t > p.reset + backFor {
                sent.removeAll { $0 == id }
            } else {
                alerts.append(QuotaAlert(id: id, q: q, kind: .back))
            }
        }

        for info in open {
            let q = info.q, reset = info.end.timeIntervalSince1970
            func add(_ kind: Kind) -> String? {
                let window = kind == .back ? q.provider + "|" + q.label : q.id
                let known = sent.compactMap(parse).contains {
                    $0.window == window && $0.kind == kind && abs($0.reset - reset) < QuotaMath.resetTolerance
                }
                guard !known else { return nil }
                let id = window + "@" + String(Int(reset / 60)) + kind.rawValue
                sent.append(id)
                return id
            }
            if info.isExhausted {
                if wanted.back { _ = add(.back) }  // sent later
                if wanted.full, let id = add(.full) { alerts.append(QuotaAlert(id: id, q: q, kind: .full)) }
            } else if wanted.threshold > 0 && info.remaining <= Double(wanted.threshold) {
                if let id = add(.low) { alerts.append(QuotaAlert(id: id, q: q, kind: .low)) }
            } else if wanted.runOut, let at = info.runsOutAt, info.elapsed >= 0.2, q.usedPercent >= 20 {
                // Earlier in the window, a short burst of work would be enough to trigger it.
                if let id = add(.runOut) { alerts.append(QuotaAlert(id: id, q: q, kind: .runOut, runsOutAt: at)) }
            }
        }
        return (alerts, sent)
    }

    struct Parsed {
        var window: String, reset: Double, kind: Kind
        /// The window a `back` alert waits for.
        var backWindow: QuotaWindow? {
            let p = window.split(separator: "|")
            return p.count == 2 ? QuotaWindow(provider: String(p[0]), label: String(p[1]), usedPercent: 0, source: "") : nil
        }
    }

    static func parse(_ id: String) -> Parsed? {
        let kind = Kind.allCases.first { $0 != .low && id.hasSuffix($0.rawValue) } ?? .low
        let parts = id.dropLast(kind.rawValue.count).split(separator: "@")
        guard parts.count == 2, let minutes = Double(parts[1]) else { return nil }
        return Parsed(window: String(parts[0]), reset: minutes * 60, kind: kind)
    }
}
