import SwiftUI

/// What the AIs cost by day of the week and hour of the day, over the period and filters shown.
struct HourGrid: Equatable {
    /// cells[day][hour]: day 0 is Monday, hour 0 is midnight, local time.
    var cells: [[Double]] = Array(repeating: Array(repeating: 0, count: 24), count: 7)
    var total = 0.0

    /// Evenings and nights: from 8 pm to 6 am.
    static let lateHours = Set(Array(20...23) + Array(0..<6))
    /// Below these, the card has too little to say.
    static let minCells = 8
    static let minTotal = 1.0

    init() {}

    init(_ hours: [HourBucket], filter f: UsageFilter, calendar cal: Calendar = .current) {
        for b in hours where b.cost > 0
            && (f.provider == nil || b.provider == f.provider)
            && (f.model == nil || b.model == f.model)
            && (f.project == nil || b.projectKey == f.project) {
            let c = cal.dateComponents([.year, .month, .day, .weekday, .hour], from: Date(timeIntervalSince1970: Double(b.hour) * 3600))
            let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            if let from = f.from, day < from { continue }
            if let to = f.to, day > to { continue }
            // Calendar weekdays start on Sunday (1); here Monday comes first.
            let row = ((c.weekday ?? 2) + 5) % 7
            cells[row][c.hour ?? 0] += b.cost
            total += b.cost
        }
    }

    var isWorthShowing: Bool { total >= Self.minTotal && cells.joined().filter { $0 > 0 }.count >= Self.minCells }
    var peak: Double { cells.joined().max() ?? 0 }
    var byHour: [Double] { (0..<24).map { h in cells.reduce(0) { $0 + $1[h] } } }
    var byDay: [Double] { cells.map { $0.reduce(0, +) } }
    var dearestHour: Int { byHour.indices.max { byHour[$0] < byHour[$1] } ?? 0 }
    var dearestDay: Int { byDay.indices.max { byDay[$0] < byDay[$1] } ?? 0 }
    /// Part of the spend made in the evening or at night, from 0 to 1.
    var lateShare: Double {
        guard total > 0 else { return 0 }
        return byHour.enumerated().filter { Self.lateHours.contains($0.offset) }.reduce(0) { $0 + $1.element } / total
    }
}

extension Store {
    func hourGrid(_ filter: UsageFilter) -> HourGrid { HourGrid(hours, filter: filter) }
}

/// Day names starting on Monday, in the app's language.
func weekdayNames(short: Bool) -> [String] {
    var cal = Calendar(identifier: .gregorian)
    cal.locale = Lang.locale
    let names = short ? cal.shortWeekdaySymbols : cal.weekdaySymbols
    return Array(names[1...]) + [names[0]]
}

func hourName(_ h: Int) -> String { Lang.french ? "\(h) h" : (h == 0 ? "12 am" : h < 12 ? "\(h) am" : h == 12 ? "12 pm" : "\(h - 12) pm") }

/// Heat map of the week: one row a day, one square an hour. The darker, the dearer.
struct HourHeatmapCard: View {
    let grid: HourGrid
    var tint: Color = EmberTokens.Colors.accent

    var body: some View {
        let days = weekdayNames(short: true), long = weekdayNames(short: false)
        Section_(title: tr("Heures chères", "Costly hours"),
                 trailing: tr("Pic : \(long[grid.dearestDay]) vers \(hourName(grid.dearestHour))",
                              "Peak: \(long[grid.dearestDay]) around \(hourName(grid.dearestHour))"), fold: "hours") {
            AnyView(VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 24) {
                    ChartStat(label: tr("Heure la plus chère", "Costliest hour"), value: hourName(grid.dearestHour), big: true)
                    ChartStat(label: tr("Jour le plus cher", "Costliest day"), value: long[grid.dearestDay].capitalized)
                    ChartStat(label: tr("Soir et nuit (20 h – 6 h)", "Evening and night (8 pm – 6 am)"), value: pct(grid.lateShare * 100))
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(0..<7, id: \.self) { d in
                        HStack(spacing: 3) {
                            Text(days[d]).font(.caption2).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
                            ForEach(0..<24, id: \.self) { h in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(fill(grid.cells[d][h]))
                                    .frame(height: 14).frame(maxWidth: .infinity)
                                    .help("\(long[d].capitalized) \(hourName(h)) — \(money(grid.cells[d][h]))")
                            }
                        }
                    }
                    HStack(spacing: 3) {
                        Color.clear.frame(width: 34, height: 1)
                        ForEach(0..<24, id: \.self) { h in
                            Text(h % 6 == 0 ? (Lang.french ? "\(h) h" : hourName(h)) : "")
                                .font(.caption2).foregroundStyle(.secondary).fixedSize()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .accessibilityHidden(true)
            })
        }
        .accessibilityElement(children: .combine)
    }

    /// Square root, so a few very dear hours don't leave every other square blank.
    func fill(_ v: Double) -> Color {
        guard v > 0, grid.peak > 0 else { return Color.secondary.opacity(0.08) }
        return tint.opacity(0.15 + 0.85 * (v / grid.peak).squareRoot())
    }
}
