import Foundation

/// A conversation that costs a lot in a short time: often an AI stuck in a loop.
enum SessionAlert {
    /// The time over which the spend is counted.
    static let window: TimeInterval = 3600
    /// Limits offered in the settings, in dollars per hour.
    static let limits = [10, 20, 50, 100]
    /// How many sessions already told are remembered.
    static let keep = 30

    /// A session's cost as Ember saw it at a given time.
    struct Seen: Equatable {
        var at: Date
        var cost: Double
    }

    /// Spend of a session during the last hour. A session younger than that counts whole; an older one counts
    /// from the first time Ember saw it in the hour, so it never counts more than it spent.
    static func lastHour(_ s: SessionInfo, seen: [Seen], now: Date) -> Double {
        if s.start >= now.addingTimeInterval(-window) { return s.cost }
        guard let base = seen.first(where: { $0.at >= now.addingTimeInterval(-window) }) else { return 0 }
        return max(0, s.cost - base.cost)
    }
}

extension Store {
    /// Notes the cost of each live conversation, then tells once about any that passed the limit in the last hour.
    func checkSessions(now: Date = Date()) {
        let live = sessions.filter { now.timeIntervalSince($0.last) < SessionInfo.pause }
        let from = now.addingTimeInterval(-SessionAlert.window)
        var seen: [String: [SessionAlert.Seen]] = [:]
        for s in live {
            var list = (sessionSeen[s.id] ?? []).filter { $0.at >= from }
            if list.last?.cost != s.cost || list.isEmpty { list.append(.init(at: now, cost: s.cost)) }
            seen[s.id] = list
        }
        sessionSeen = seen
        guard sessionAlert > 0 else { return }

        let told = Set(sessionAlertSent.split(separator: "\n").map(String.init))
        for s in live where !told.contains(s.id) {
            let spent = SessionAlert.lastHour(s, seen: seen[s.id] ?? [], now: now)
            guard spent >= Double(sessionAlert) else { continue }
            let what = [s.project.isEmpty ? nil : tr("« \(s.project) »", "“\(s.project)”"), providerName(s.provider)].compactMap { $0 }.joined(separator: " · ")
            alert(Notice(title: tr("Ember — conversation coûteuse", "Ember — costly conversation"),
                         body: tr("\(what) : \(money(spent)) dans la dernière heure. Une IA tourne peut-être en boucle.",
                                  "\(what): \(money(spent)) in the last hour. An AI may be stuck in a loop."),
                         id: "session " + s.id, page: s.provider, session: s.id)) {
                let list = self.sessionAlertSent.split(separator: "\n").map(String.init) + [s.id]
                self.sessionAlertSent = list.suffix(SessionAlert.keep).joined(separator: "\n")
            }
        }
    }
}
