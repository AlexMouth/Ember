import Foundation

/// Several conversations running at once: each one alone looks cheap, together they add up fast.
enum ParallelRun {
    /// Numbers of conversations offered in the settings.
    static let counts = [3, 5, 10]
    static let defaultCount = 3
    /// The time over which the spend per minute is counted.
    static let window: TimeInterval = 600
    /// Least time between two alerts.
    static let gap: TimeInterval = 7200

    /// Spend per minute of all the conversations together over the last ten minutes, from the costs Ember
    /// noted at each scan. Unknown before two minutes of notes.
    static func perMinute(_ seen: [[SessionAlert.Seen]], now: Date) -> Double? {
        let from = now.addingTimeInterval(-window)
        var spent = 0.0
        var start = now
        for list in seen {
            guard let last = list.last, let first = list.first else { continue }
            let base = list.last(where: { $0.at <= from }) ?? first
            spent += max(0, last.cost - base.cost)
            start = min(start, max(base.at, from))
        }
        let minutes = now.timeIntervalSince(start) / 60
        return minutes >= 2 ? spent / minutes : nil
    }

    static func sentence(count: Int, perMinute: Double) -> String {
        tr("\(count) conversations tournent en même temps : \(cents(perMinute)) par minute en tout, soit \(money(perMinute * 60)) par heure.",
           "\(count) conversations are running at once: \(cents(perMinute)) a minute together, or \(money(perMinute * 60)) an hour.")
    }
}

extension Store {
    /// Spend per minute of the live conversations together, nil when unknown.
    func parallelRate(_ live: [SessionInfo], now: Date = Date()) -> Double? {
        ParallelRun.perMinute(live.map { sessionSeen[$0.id] ?? [] }, now: now)
    }

    /// Tells when many conversations run at once, at most every two hours. Runs after `checkSessions`,
    /// which notes their costs.
    func checkParallel(now: Date = Date()) {
        guard parallelAlert > 0, now.timeIntervalSince1970 - parallelAlertSent >= ParallelRun.gap else { return }
        let live = sessions.filter { now.timeIntervalSince($0.last) < SessionInfo.pause }
        guard live.count >= parallelAlert, let rate = parallelRate(live, now: now), rate > 0 else { return }
        alert(Notice(title: tr("Ember — plusieurs IA en même temps", "Ember — several AIs at once"),
                     body: ParallelRun.sentence(count: live.count, perMinute: rate), id: "parallel")) {
            self.parallelAlertSent = now.timeIntervalSince1970
        }
    }
}
