import Charts
import SwiftUI

struct SpendHeatmap: View {
    /// Cost of each agent or model, by day.
    let details: [String: [(name: String, cost: Double)]]
    /// Day shown alone in the page, and what a click on a square does.
    var selected: String?
    var pick: (Date) -> Void = { _ in }
    static let cell: CGFloat = 13, gap: CGFloat = 3, monthHeight: CGFloat = 15
    var cell: CGFloat { Self.cell }
    var gap: CGFloat { Self.gap }

    /// The day under the pointer. The gap after a square belongs to it, so the details don't flicker between two squares.
    static func index(at p: CGPoint, cols: Int, count: Int) -> Int? {
        let step = cell + gap, y = p.y - monthHeight - gap
        guard p.x >= 0, y >= 0 else { return nil }
        let c = Int(p.x / step), r = Int(y / step)
        guard c < cols, r < 7, c * 7 + r < count else { return nil }
        return c * 7 + r
    }

    /// The day reached from day `i`: by one for a day, by seven for a week. Stays put past either end.
    static func move(_ i: Int, by step: Int, count: Int) -> Int {
        (0..<count).contains(i + step) ? i + step : i
    }

    static func dayName(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Lang.locale).weekday(.wide).day().month(.wide).year()).capitalizedFirst
    }

    /// What VoiceOver reads for a day: the same content as the details shown beside its square.
    static func spoken(_ date: Date, rows: [(name: String, cost: Double)], alone: Bool) -> String {
        var parts = [dayName(date)] + tipLines(rows).map { tr("\($0.0) : \(money($0.1))", "\($0.0): \(money($0.1))") }
        if alone { parts.append(tr("Seul jour affiché", "Only day shown")) }
        return parts.joined(separator: ". ")
    }

    /// The total, then the most expensive lines. The others are added up.
    static func tipLines(_ rows: [(name: String, cost: Double)], limit: Int = 4) -> [(String, Double)] {
        let sorted = rows.sorted { ($0.cost, $1.name) > ($1.cost, $0.name) }
        guard sorted.count > 1 else { return sorted.isEmpty ? [(tr("Dépense", "Spend"), 0)] : sorted.map { ($0.name, $0.cost) } }
        let shown = sorted.count <= limit + 1 ? sorted.count : limit
        var lines = [("Total", sorted.reduce(0) { $0 + $1.cost })] + sorted.prefix(shown).map { ($0.name, $0.cost) }
        if shown < sorted.count { lines.append((tr("Autres", "Others"), sorted.dropFirst(shown).reduce(0) { $0 + $1.cost })) }
        return lines
    }

    static func level(_ c: Double, max m: Double) -> Int {
        guard c > 0, m > 0 else { return 0 }
        return 1 + min(3, Int((c / m).squareRoot() * 4))
    }
    static func fill(_ l: Int) -> Color {
        l == 0 ? Color.primary.opacity(0.12) : ramp[l - 1]
    }
    /// The more expensive the day, the further from the background: darker in light mode, lighter in dark mode.
    /// Each step has at least 1.4 times the contrast of the one before, empty squares included.
    private static let ramp: [Color] = [(0xF5A04A, 0x8A4A0C), (0xD9730D, 0xBF690F), (0xAB4F06, 0xF09A2E), (0x6F2E03, 0xFFD08A)]
        .map { (light: Int, dark: Int) -> Color in
            Color(nsColor: NSColor(name: nil) { look in
                let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                let red = CGFloat((hex >> 16) & 0xFF), green = CGFloat((hex >> 8) & 0xFF), blue = CGFloat(hex & 0xFF)
                return NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
            })
        }

    var body: some View {
        GeometryReader { g in
            let cols = max(8, min(53, Int((g.size.width - 24) / (cell + gap))))
            grid(cols: cols)
        }
        .frame(height: 7 * (cell + gap) + Self.monthHeight + 4 + 72)
    }

    func grid(cols: Int) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let wd = (cal.component(.weekday, from: today) + 5) % 7               // 0 = Monday
        let start = cal.date(byAdding: .day, value: -(wd + 7 * (cols - 1)), to: today)!
        let days: [(date: Date, key: String)] = (0..<(cols * 7)).compactMap { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            return d > today ? nil : (d, Day.string(d))
        }
        let costs = days.map { (details[$0.key] ?? []).reduce(0) { $0 + $1.cost } }
        let mx = costs.max() ?? 0
        let total = costs.reduce(0, +), active = costs.filter { $0 > 0 }.count
        let rec = zip(days, costs).max { $0.1 < $1.1 }
        let fmt = Date.FormatStyle(locale: Lang.locale).day().month(.abbreviated)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 24) {
                ChartStat(label: tr("\(cols) dernières semaines", "Last \(cols) weeks"), value: money(total), big: true)
                ChartStat(label: tr("Jours actifs", "Active days"), value: "\(active)")
                if let rec, rec.1 > 0 { ChartStat(label: tr("Jour record", "Best day"), value: money(rec.1) + " · " + rec.0.date.formatted(fmt)) }
                Spacer()
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: gap) {
                    Text(" ").font(.system(size: 11)).frame(height: Self.monthHeight)
                    ForEach(0..<7, id: \.self) { r in
                        Text(r == 0 ? tr("L", "M") : r == 2 ? tr("M", "W") : r == 4 ? tr("V", "F") : "").font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16, height: cell)
                    }
                }
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<cols, id: \.self) { c in
                        let first = cal.date(byAdding: .day, value: c * 7, to: start)!
                        let prevFirst = cal.date(byAdding: .day, value: (c - 1) * 7, to: start)!
                        // First column only gets a label if its month lasts long enough not to collide with the next one.
                        let newMonth = c == 0 ? cal.component(.day, from: first) <= 14
                            : cal.component(.month, from: first) != cal.component(.month, from: prevFirst)
                        VStack(spacing: gap) {
                            Text(newMonth && c < cols - 2 ? first.formatted(Date.FormatStyle(locale: Lang.locale).month(.abbreviated)) : "")
                                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize().frame(width: cell, height: Self.monthHeight, alignment: .leading)
                            ForEach(0..<7, id: \.self) { r in
                                let i = c * 7 + r
                                if i < days.count {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Self.fill(Self.level(costs[i], max: mx)))
                                        .frame(width: cell, height: cell)
                                } else {
                                    Color.clear.frame(width: cell, height: cell)
                                }
                            }
                        }
                    }
                }
                .accessibilityHidden(true)  // `HeatmapHover` speaks for the squares: up to 371 elements would be too many
                .overlay { HeatmapHover(days: days, details: details, cols: cols, selected: selected, pick: pick) }
            }
            .zIndex(1)                                                        // the details go over the legend
            HStack(spacing: 4) {
                Text(tr("moins", "less")).font(.caption).foregroundStyle(.secondary)
                ForEach(0..<5, id: \.self) { l in RoundedRectangle(cornerRadius: 2).fill(Self.fill(l)).frame(width: 10, height: 10) }
                Text(tr("plus", "more")).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 12)
                let help = selected == nil ? tr("Clique sur un jour pour n'afficher que lui.", "Click a day to show only that day.") : tr("Clique à nouveau dessus pour ne plus l'afficher seul.", "Click it again to stop showing it alone.")
                ViewThatFits(in: .horizontal) {
                    Text(help + tr(" Au clavier : Tab, flèches et Entrée.", " With the keyboard: Tab, arrows and Return."))
                    Text(help)
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .accessibilityHidden(true)
        }
    }
}

final class HeatmapSel: ObservableObject {
    @Published var index: Int?  // under the pointer
    /// Day reached with the keyboard or VoiceOver. A day, not a position: positions change with the width and at midnight.
    @Published var day: String?
    /// The keyboard is in use: the day it reached is shown, with its details. A click hides them.
    @Published var keys = false

    /// When Tab was last pressed. SwiftUI reports the focus late, once `NSApp.currentEvent` is no longer that key.
    private var lastTab = -Double.infinity
    private var monitor: Any?

    init() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 48 { self?.lastTab = ProcessInfo.processInfo.systemUptime }
            return event
        }
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    /// Whether the focus that just changed was moved with Tab.
    var movedWithTab: Bool { ProcessInfo.processInfo.systemUptime - lastTab < 0.5 }
}

/// Follows the pointer, the keyboard and VoiceOver over the calendar. It is a view of its own, so moving around
/// does not redraw every square.
struct HeatmapHover: View {
    let days: [(date: Date, key: String)]
    let details: [String: [(name: String, cost: Double)]]
    let cols: Int
    let selected: String?
    let pick: (Date) -> Void
    @StateObject private var sel = HeatmapSel()
    @FocusState private var focused: Bool

    /// The day the keyboard and VoiceOver act on: the last one reached, else the one shown alone, else today.
    private var current: Int {
        days.firstIndex { $0.key == sel.day } ?? days.firstIndex { $0.key == selected } ?? days.count - 1
    }

    private func spoken(_ i: Int) -> String {
        SpendHeatmap.spoken(days[i].date, rows: details[days[i].key] ?? [], alone: days[i].key == selected)
    }

    private func move(by step: Int) {
        sel.day = days[SpendHeatmap.move(current, by: step, count: days.count)].key
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        // Arrows come with their own modifiers (`.numericPad`): only these three make a shortcut.
        guard press.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .ignored }
        let steps: [KeyEquivalent: Int] = [.upArrow: -1, .downArrow: 1, .leftArrow: -7, .rightArrow: 7]
        sel.keys = true
        sel.index = nil
        if let step = steps[press.key] {
            move(by: step)
            AccessibilityNotification.Announcement(spoken(current)).post()
        } else if press.phase == .down {
            let i = current
            sel.day = days[i].key  // stays there when the page goes back to the previous period
            AccessibilityNotification.Announcement(days[i].key == selected ? tr("Retour à la période précédente", "Back to the previous period") : tr("Seul jour affiché", "Only day shown")).post()
            pick(days[i].date)
        }
        return .handled  // at either end too, or the page would scroll
    }

    var body: some View {
        Rectangle().fill(Color.clear).contentShape(Rectangle())
            .focusable()
            .focused($focused)
            .focusEffectDisabled()  // the day itself is outlined
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .space], phases: [.down, .repeat]) { press($0) }
            .onChange(of: focused) { _, now in
                // Only Tab shows the outline on arrival: a click, or a window that opens, can also give the focus.
                sel.keys = now && sel.movedWithTab
            }
            .onContinuousHover { phase in
                var i: Int?
                if case .active(let p) = phase { i = SpendHeatmap.index(at: p, cols: cols, count: days.count) }
                if i != sel.index { sel.index = i }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                // The page can move after the first click: the second one of a double-click would pick another day.
                if let e = NSApp.currentEvent, e.type == .leftMouseUp || e.type == .leftMouseDown, e.clickCount > 1 { return }
                if let i = SpendHeatmap.index(at: tap.location, cols: cols, count: days.count) {
                    sel.day = days[i].key
                    sel.keys = false
                    pick(days[i].date)
                }
            })
            .overlay(alignment: .topLeading) {
                if let i = days.firstIndex(where: { $0.key == selected }) { ring(i, width: 2.5).allowsHitTesting(false) }
            }
            .overlay(alignment: .topLeading) {
                if let i = sel.index, i < days.count {
                    tip(i).allowsHitTesting(false)
                } else if focused, sel.keys {
                    tip(current, focus: true).allowsHitTesting(false)
                }
            }
            .modifier(Spoken(grid: self))
    }

    /// VoiceOver for the calendar, apart from the body: the whole chain was too slow to type-check.
    struct Spoken: ViewModifier {
        let grid: HeatmapHover

        func body(content: Content) -> some View {
            content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Calendrier des dépenses", "Spend calendar"))
            .accessibilityValue(grid.spoken(grid.current))
            .accessibilityHint(tr("Change de jour avec les flèches ou les actions. Active pour n'afficher que ce jour, ou pour revenir.", "Change day with the arrows or the actions. Activate to show only this day, or to go back."))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: grid.move(by: 1)
                case .decrement: grid.move(by: -1)
                @unknown default: break
                }
            }
            .accessibilityAction { grid.pick(grid.days[grid.current].date) }
            // macOS shows a button, whose value may not be adjustable with VoiceOver: each move is an action too.
            .accessibilityAction(named: tr("Jour précédent", "Previous day")) { grid.move(by: -1) }
            .accessibilityAction(named: tr("Jour suivant", "Next day")) { grid.move(by: 1) }
            .accessibilityAction(named: tr("Semaine précédente", "Previous week")) { grid.move(by: -7) }
            .accessibilityAction(named: tr("Semaine suivante", "Next week")) { grid.move(by: 7) }
        }
    }

    func ring(_ i: Int, width: CGFloat, color: Color = .primary, outset: CGFloat = 0) -> some View {
        let cell = SpendHeatmap.cell, step = cell + SpendHeatmap.gap
        return RoundedRectangle(cornerRadius: 3 + outset, style: .continuous)
            .strokeBorder(color, lineWidth: width)
            .padding(-outset)
            .frame(width: cell, height: cell)
            .offset(x: CGFloat(i / 7) * step, y: SpendHeatmap.monthHeight + SpendHeatmap.gap + CGFloat(i % 7) * step)
    }

    func tip(_ i: Int, focus: Bool = false) -> some View {
        let cell = SpendHeatmap.cell, step = cell + SpendHeatmap.gap
        let c = i / 7, r = i % 7, left = c >= cols / 2
        let x = CGFloat(c) * step
        return ZStack(alignment: .topLeading) {
            // Around the square for the keyboard, so it also shows on the day already outlined.
            if focus { ring(i, width: 2, color: .accentColor, outset: 2.5) } else { ring(i, width: 1.5, color: .primary.opacity(0.7)) }
            // Beside the square, on the side with more room, and level with its half of the calendar.
            HoverTip(lines: SpendHeatmap.tipLines(details[days[i].key] ?? []).map { ($0.0, money($0.1)) },
                     title: SpendHeatmap.dayName(days[i].date))
                .fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Alignment(horizontal: left ? .trailing : .leading, vertical: r > 3 ? .bottom : .top))
                .padding(left ? .trailing : .leading, left ? CGFloat(cols) * step - SpendHeatmap.gap - x + 6 : x + cell + 6)
        }
    }
}
