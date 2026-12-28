import SwiftUI

/// Under the quiet days: one line per kind of badge, with the next one to win.
struct BadgeRows: View {
    @EnvironmentObject var store: Store
    let state: Store.RewardsState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach([RewardBadge.Family.quiet, .budget, .month], id: \.self) { family in
                let row = state.badges.filter { $0.family == family }
                if !row.isEmpty { line(family, row) }
            }
        }
    }

    private func line(_ family: RewardBadge.Family, _ row: [RewardBadge]) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(row) { BadgeDot(badge: $0, date: store.earnedDate($0.id)) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title(family)).font(.callout.weight(.medium))
                Text(nextText(row)).font(.caption).foregroundStyle(EmberTokens.Colors.muted).monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func title(_ family: RewardBadge.Family) -> String {
        switch family {
        case .quiet: tr("Jours sans IA", "Days without AI")
        case .budget: tr("Jours sous le budget", "Days under budget")
        case .month: tr("Mois réussis", "Months won")
        }
    }

    private func nextText(_ row: [RewardBadge]) -> String {
        guard let next = Rewards.next(row) else { return tr("Tous les badges sont gagnés", "Every badge is won") }
        let unit = next.family == .month ? tr("mois", next.goal > 1 ? "months" : "month") : tr("jours d'affilée", "days in a row")
        return tr("Prochain : \(next.goal) \(unit) (\(min(next.progress, next.goal))/\(next.goal))",
                  "Next: \(next.goal) \(unit) (\(min(next.progress, next.goal))/\(next.goal))")
    }
}

/// One badge: filled once won, a ring of progress before. Its name and date show on hover.
struct BadgeDot: View {
    let badge: RewardBadge
    let date: Date?

    var tint: Color {
        switch badge.family { case .quiet: Palette.cursor.color; case .budget: Palette.codex.color; case .month: EmberTokens.Colors.accent }
    }

    var body: some View {
        let f = min(Double(badge.progress) / Double(badge.goal), 1)
        ZStack {
            Circle().fill(badge.earned ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(EmberTokens.Colors.track))
            if !badge.earned && f > 0 {
                Circle().trim(from: 0, to: f).stroke(tint.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(1)
            }
            Image(systemName: badge.symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(badge.earned ? AnyShapeStyle(.white) : AnyShapeStyle(EmberTokens.Colors.quiet))
        }
        .frame(width: 28, height: 28)
        .help(badge.title + " — " + caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.title + ", " + caption)
    }

    var caption: String {
        if badge.earned { return date.map { tr("gagné le \(shortDay($0))", "won on \(shortDay($0))") } ?? tr("gagné", "won") }
        return "\(min(badge.progress, badge.goal))/\(badge.goal)"
    }
}

/// Embers rising for a few seconds, for a month won.
struct EmberRain: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var clock = Start()
    final class Start: ObservableObject { let at = Date() }

    static let length = 5.0

    /// A fixed moment of the rain, for pictures.
    var still: Double? = nil

    var body: some View {
        if let still { rain(still) } else if reduceMotion { EmptyView() } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: Date().timeIntervalSince(clock.at) > Self.length)) { tl in
                rain(tl.date.timeIntervalSince(clock.at))
            }
        }
    }

    private func rain(_ t: Double) -> some View {
        Canvas { ctx, size in
            guard t < Self.length else { return }
            for i in 0..<26 {
                let seed = Double(i) * 12.9898
                let x0 = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude
                let speed = 0.25 + (cos(seed) * 9631.17).truncatingRemainder(dividingBy: 1).magnitude * 0.35
                let delay = Double(i % 9) * 0.18
                let p = (t - delay) * speed
                guard p > 0, p < 1.2 else { continue }
                let x = size.width * x0 + sin(t * 2 + seed) * 6
                let y = size.height * (1.05 - p)
                let r = 1.6 + 1.6 * (1 - p)
                let fade = min(1, (Self.length - t) / 1.2) * max(0, 1 - p)
                let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                ctx.fill(Circle().path(in: rect.insetBy(dx: -r, dy: -r)), with: .color(EmberTokens.Colors.accent.opacity(0.18 * fade)))
                ctx.fill(Circle().path(in: rect), with: .color((i % 3 == 0 ? Palette.gaugeStart.color : EmberTokens.Colors.accent).opacity(0.9 * fade)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Top of the goal card when last month met the goal.
struct MonthWinBanner: View {
    let win: MonthWin
    var still: Double? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flame.fill").font(.title2).foregroundStyle(EmberTokens.Colors.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Mois réussi !", "Month won!")).font(EmberTokens.Typography.cardTitle)
                Text(tr("Objectif tenu en \(Day.date(win.month + "-01").map(monthName) ?? win.month).", "Goal met in \(Day.date(win.month + "-01").map(monthName) ?? win.month)."))
                    .font(.callout).foregroundStyle(EmberTokens.Colors.muted)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EmberTokens.Colors.alertBack))
        .overlay(EmberRain(still: still))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
