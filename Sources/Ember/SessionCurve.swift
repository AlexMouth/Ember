import Charts
import SwiftUI

/// The price of each message of a conversation, from first to last.
enum SessionCurve {
    /// Longer conversations are averaged by groups of messages, to keep the saved scan small.
    static let maxPoints = 40

    nonisolated static func points(_ costs: [Double]) -> [Double] {
        let n = costs.count
        let round = { (v: Double) in (v * 100_000).rounded() / 100_000 }
        guard n > maxPoints else { return costs.map(round) }
        return (0..<maxPoints).map { i in
            let part = costs[(i * n / maxPoints)..<((i + 1) * n / maxPoints)]
            return round(part.reduce(0, +) / Double(part.count))
        }
    }

    /// Number of the message (from 1) a point stands for: the middle of its group.
    static func message(_ i: Int, of s: SessionInfo) -> Double {
        let count = s.curve?.count ?? 0
        guard count > 0, s.mainMessages > count else { return Double(i + 1) }
        let step = Double(s.mainMessages) / Double(count)
        return (Double(i) + 0.5) * step + 0.5
    }

    /// Everything told under the curve.
    static func sentences(_ s: SessionInfo) -> [String] { [summary(s), AutoSummary.sentence(s.summaries ?? []), agents(s), tools(s)].compactMap { $0 } }

    /// The share of the sub-agents, which the curve leaves out.
    static func agents(_ s: SessionInfo) -> String? {
        guard let n = s.agents, let m = s.agentMessages, let c = s.agentCost, s.cost > 0 else { return nil }
        let share = smallPct(c / s.cost * 100)
        return n == 1
            ? tr("1 sous-agent a travaillé à part : \(m) messages, \(cents(c)), soit \(share) du prix. La courbe ne le compte pas.",
                 "1 sub-agent worked on the side: \(m) messages, \(cents(c)), \(share) of the price. The curve leaves it out.")
            : tr("\(n) sous-agents ont travaillé à part : \(m) messages, \(cents(c)), soit \(share) du prix. La courbe ne les compte pas.",
                 "\(n) sub-agents worked on the side: \(m) messages, \(cents(c)), \(share) of the price. The curve leaves them out.")
    }

    /// Its heaviest tools, as an estimate.
    static func tools(_ s: SessionInfo) -> String? {
        let top = ToolCost.rows([s]).filter { $0.id != ToolCost.other && $0.share >= 0.05 }.prefix(3)
        guard !top.isEmpty else { return nil }
        return tr("Outils qui pèsent le plus (estimation) : ", "Heaviest tools (estimate): ")
            + top.map { "\(ToolCost.name($0)) \(pct($0.share * 100))" }.joined(separator: ", ") + "."
    }

    /// What the curve says, in a sentence.
    static func summary(_ s: SessionInfo) -> String {
        if let r = LongConversation.times(s), let last = s.lastCost {
            return tr("Le dernier message a coûté \(cents(last)), \(LongConversation.timesText(r)) par rapport au début : chaque message renvoie toute la conversation.",
                      "The last message cost \(cents(last)), \(LongConversation.timesText(r)) vs the start: each message sends the whole conversation again.")
        }
        return tr("Le prix des messages est resté à peu près stable.", "The price of the messages stayed about the same.")
    }
}

/// A moment when Claude Code replaced the start of a conversation with a summary, to make room.
struct AutoSummary: Codable, Equatable, Sendable {
    /// Messages sent before it.
    var after: Int
    /// Average price of the few messages before and after it.
    var costBefore: Double
    var costAfter: Double

    static let window = 5

    static func crowded(_ list: [AutoSummary]) -> Bool { list.count > 15 }

    /// Leaves out the ones with no message on either side: nothing to compare.
    static func all(_ marks: [Entry], times: [Double], costs: [Double]) -> [AutoSummary] {
        marks.compactMap { m in
            let n = times.partitioningIndex { $0 > m.ts }
            guard n > 0, n < costs.count else { return nil }
            let before = costs[max(0, n - window)..<n], after = costs[n..<min(costs.count, n + window)]
            return AutoSummary(after: n, costBefore: before.reduce(0, +) / Double(before.count), costAfter: after.reduce(0, +) / Double(after.count))
        }
    }

    static func sentence(_ list: [AutoSummary]) -> String? {
        guard !list.isEmpty else { return nil }
        let mean = { (v: [Double]) in v.reduce(0, +) / Double(v.count) }
        let from = cents(mean(list.map(\.costBefore))), to = cents(mean(list.map(\.costAfter)))
        return list.count == 1
            ? tr("Claude Code a résumé la conversation après le message \(list[0].after) : un message coûtait \(from) juste avant, \(to) juste après.",
                 "Claude Code summarized the conversation after message \(list[0].after): a message cost \(from) just before, \(to) just after.")
            : tr("Claude Code a résumé la conversation \(list.count) fois (\(crowded(list) ? "petits traits en bas" : "traits verticaux")) : un message coûtait en moyenne \(from) juste avant, \(to) juste après.",
                 "Claude Code summarized the conversation \(list.count) times (\(crowded(list) ? "small ticks at the bottom" : "vertical lines")): a message cost \(from) on average just before, \(to) just after.")
    }
}

extension Array {
    /// First index where `test` holds, in an array sorted for it.
    func partitioningIndex(_ test: (Element) -> Bool) -> Int {
        var lo = 0, hi = count
        while lo < hi { let mid = (lo + hi) / 2; if test(self[mid]) { hi = mid } else { lo = mid + 1 } }
        return lo
    }
}

/// Opens the price curve of a conversation from the session list.
struct SessionCurveView: View {
    let s: SessionInfo

    var body: some View {
        let points = Array((s.curve ?? []).enumerated())
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.shownTitle ?? s.projectTitle).font(.headline).lineLimit(2).frame(maxWidth: 380, alignment: .leading)
                if let project = s.projectBesideTitle { Text(project).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Text(tr("\(s.messages) messages · \(money(s.cost)) · prix de chaque message", "\(s.messages) messages · \(money(s.cost)) · price of each message"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(points, id: \.offset) { p in
                    AreaMark(x: .value(tr("Message", "Message"), SessionCurve.message(p.offset, of: s)), y: .value(tr("Coût", "Cost"), p.element))
                    .foregroundStyle(LinearGradient(colors: [EmberTokens.Colors.accent.opacity(0.28), EmberTokens.Colors.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value(tr("Message", "Message"), SessionCurve.message(p.offset, of: s)), y: .value(tr("Coût", "Cost"), p.element))
                    .foregroundStyle(EmberTokens.Colors.accent).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
                }
                ForEach(Array((s.summaries ?? []).enumerated()), id: \.offset) { m in
                    // Many full-height lines would hide the curve: they become ticks at the bottom.
                    RuleMark(x: .value(tr("Résumé automatique", "Automatic summary"), Double(m.element.after) + 0.5),
                             yStart: .value("", 0), yEnd: .value("", (points.map(\.element).max() ?? 0) * (AutoSummary.crowded(s.summaries ?? []) ? 0.07 : 1)))
                        .foregroundStyle(Color.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: AutoSummary.crowded(s.summaries ?? []) ? [] : [4, 3]))
                }
            }
            .chartXScale(domain: 1...max(2, Double(s.mainMessages)))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n))") } }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Double.self), !Discreet.hides { Text(cents(n)) } }
                }
            }
            .frame(width: 380, height: 170)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Prix de chaque message", "Price of each message"))
            .accessibilityValue(SessionCurve.sentences(s).joined(separator: " "))
            ForEach(SessionCurve.sentences(s), id: \.self) {
                Text($0).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading)
            }
            if (s.curve?.count ?? 0) < s.mainMessages {
                Text(tr("Chaque point est la moyenne de plusieurs messages.", "Each point is the average of several messages."))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
    }
}

struct OpenedSession: Identifiable, Equatable { let id: String }

/// The conversation an alert is about, whatever the period and filters of the page behind.
struct OpenedSessionView: View {
    @EnvironmentObject var store: Store
    let id: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let s = store.sessions.first(where: { $0.id == id }) {
                SessionCurveView(s: s)
            } else {
                Text(tr("Cette conversation n'est pas encore lue, ou son journal a été supprimé.", "This conversation is not read yet, or its log was deleted."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading).padding(16)
            }
            Button(tr("Fermer", "Close"), action: close).keyboardShortcut(.cancelAction).padding([.horizontal, .bottom], 16)
        }
    }
}
