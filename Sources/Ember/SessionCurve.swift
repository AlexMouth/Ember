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
        guard count > 0, s.messages > count else { return Double(i + 1) }
        let step = Double(s.messages) / Double(count)
        return (Double(i) + 0.5) * step + 0.5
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
            Chart(points, id: \.offset) { p in
                AreaMark(x: .value(tr("Message", "Message"), SessionCurve.message(p.offset, of: s)), y: .value(tr("Coût", "Cost"), p.element))
                    .foregroundStyle(LinearGradient(colors: [Color.orange.opacity(0.28), Color.orange.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value(tr("Message", "Message"), SessionCurve.message(p.offset, of: s)), y: .value(tr("Coût", "Cost"), p.element))
                    .foregroundStyle(Color.orange).lineStyle(StrokeStyle(lineWidth: 2)).interpolationMethod(.monotone)
            }
            .chartXScale(domain: 1...max(2, Double(s.messages)))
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
            .accessibilityValue(SessionCurve.summary(s))
            Text(SessionCurve.summary(s)).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading)
            if (s.curve?.count ?? 0) < s.messages {
                Text(tr("Chaque point est la moyenne de plusieurs messages.", "Each point is the average of several messages."))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(16)
    }
}
