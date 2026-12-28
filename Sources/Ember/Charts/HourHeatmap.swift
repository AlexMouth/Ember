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

/// Heat map of the week: one row a day, one square an hour. The stronger, the dearer.
struct HourHeatmapCard: View {
    let grid: HourGrid
    var tint: Color = EmberTokens.Colors.hot
    /// At the head of a page: the title says what the map shows.
    var heading = false

    /// Day and hour of the dearest square.
    private var peak: (day: Int, hour: Int)? {
        guard grid.peak > 0 else { return nil }
        for d in 0..<7 { if let h = grid.cells[d].firstIndex(of: grid.peak) { return (d, h) } }
        return nil
    }

    var body: some View {
        let long = weekdayNames(short: false)
        let detail = tr("Soir et nuit, de 20 h à 6 h : \(pct(grid.lateShare * 100)) de la dépense. Jour le plus cher : \(long[grid.dearestDay]).",
                        "Evening and night, 8 pm to 6 am: \(pct(grid.lateShare * 100)) of the spend. Costliest day: \(long[grid.dearestDay]).")
        Group {
            if heading, let peak {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.verdict(day: long[peak.day], hour: peak.hour)).font(EmberTokens.Typography.verdict).tracking(-0.4)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text(detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    map
                }
                .padding(26).frame(maxWidth: .infinity, alignment: .leading)
                .emberCard()
            } else {
                Section_(title: tr("Heures chères", "Costly hours"),
                         trailing: tr("Pic : \(long[grid.dearestDay]) vers \(hourName(grid.dearestHour))",
                                      "Peak: \(long[grid.dearestDay]) around \(hourName(grid.dearestHour))"), fold: "hours") {
                    AnyView(VStack(alignment: .leading, spacing: 14) {
                        map
                        Text(detail).font(.callout).foregroundStyle(EmberTokens.Colors.muted).fixedSize(horizontal: false, vertical: true)
                    })
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func verdict(day: String, hour: Int) -> String {
        tr("Le \(day) vers \(hourName(hour)), c'est ton heure la plus chère", "\(day) around \(hourName(hour)) is your costliest hour")
    }

    private var map: some View {
        let days = weekdayNames(short: true), long = weekdayNames(short: false), peak = peak
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<7, id: \.self) { d in
                HStack(spacing: 4) {
                    Text(days[d]).font(.caption).foregroundStyle(EmberTokens.Colors.muted).frame(width: 36, alignment: .leading)
                    ForEach(0..<24, id: \.self) { h in
                        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                        shape.fill(fill(grid.cells[d][h]))
                            .overlay { if let peak, peak == (d, h) { shape.strokeBorder(EmberTokens.Colors.ink, lineWidth: 1.8) } }
                            .frame(height: 20).frame(maxWidth: .infinity)
                            .help("\(long[d].capitalized) \(hourName(h)) : \(money(grid.cells[d][h]))")
                    }
                }
            }
            HStack(spacing: 4) {
                Color.clear.frame(width: 36, height: 1)
                ForEach(0..<24, id: \.self) { h in
                    Text(h % 3 == 0 ? hourName(h) : "")
                        .font(.caption).foregroundStyle(EmberTokens.Colors.muted).fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Square root, so a few very dear hours don't leave every other square blank.
    func fill(_ v: Double) -> Color {
        guard v > 0, grid.peak > 0 else { return EmberTokens.Colors.track.opacity(0.7) }
        return tint.opacity(0.15 + 0.85 * (v / grid.peak).squareRoot())
    }
}
