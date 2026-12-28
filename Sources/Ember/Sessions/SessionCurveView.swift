import Charts
import SwiftUI

/// Opens the price curve of a conversation from the session list.
struct SessionCurveView: View {
    let s: SessionInfo

    var body: some View {
        let points = Array((s.curve ?? []).enumerated())
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.shownTitle ?? s.projectTitle).font(EmberTokens.Typography.cardTitle).lineLimit(2).frame(maxWidth: 380, alignment: .leading)
                if let project = s.projectBesideTitle { Text(project).font(.caption).foregroundStyle(EmberTokens.Colors.muted).lineLimit(1) }
                Text(tr("\(s.messages) messages · \(money(s.cost)) · prix de chaque message", "\(s.messages) messages · \(money(s.cost)) · price of each message"))
                    .font(.caption).foregroundStyle(EmberTokens.Colors.muted)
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
                        .foregroundStyle(EmberTokens.Colors.muted).lineStyle(StrokeStyle(lineWidth: 1, dash: AutoSummary.crowded(s.summaries ?? []) ? [] : [4, 3]))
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
                Text($0).font(.caption).foregroundStyle(EmberTokens.Colors.muted)
                    .fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading)
            }
            if (s.curve?.count ?? 0) < s.mainMessages {
                Text(tr("Chaque point est la moyenne de plusieurs messages.", "Each point is the average of several messages."))
                    .font(.caption2).foregroundStyle(EmberTokens.Colors.faint)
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
                    .foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true).frame(width: 380, alignment: .leading).padding(16)
            }
            Button(tr("Fermer", "Close"), action: close).keyboardShortcut(.cancelAction).padding([.horizontal, .bottom], 16)
        }
    }
}
