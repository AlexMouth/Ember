import Foundation

func money(_ v: Double) -> String {
    if Discreet.hides { return Discreet.mask }
    return amount(v, digits: Currency.current.shown(v) >= 100 ? 0 : 2)
}

/// Dollars, in the currency shown, as each language writes them: "0,95 $" in French, "$0.95" in English. Never hidden: see `money`.
func amount(_ v: Double, digits: Int) -> String {
    let c = Currency.current
    return c.write(String(format: "%.\(digits)f", c.shown(v)))
}

/// A vendor's price, always in dollars. `number` is written with a point.
func inDollars(_ number: String) -> String { Currency.dollar.write(number) }

/// One decimal: "1,8" in French, "1.8" in English, "−37,0", and "+3,2" when signed.
func decimal(_ v: Double, signed: Bool = false) -> String {
    let r = (v * 10).rounded() / 10
    return (r < 0 ? "−" : signed ? "+" : "") + String(format: "%.1f", abs(r)).replacingOccurrences(of: ".", with: Lang.french ? "," : ".")
}

func compact(_ n: Int) -> String {
    let d = Double(n)
    if d >= 1e9 { return decimal(d / 1e9) + "G" }
    if d >= 1e6 { return decimal(d / 1e6) + "M" }
    if d >= 1e3 { return String(format: "%.0fk", d / 1e3) }
    return "\(n)"
}

func resetText(_ d: Date?) -> String {
    guard let d else { return "" }
    let s = d.timeIntervalSinceNow
    if s <= 0 { return tr("réinitialisé", "reset") }
    let h = Int(s / 3600), m = Int(s.truncatingRemainder(dividingBy: 3600) / 60)
    return h >= 24 ? tr("reset dans \(h / 24) j \(h % 24) h", "resets in \(h / 24)d \(h % 24)h")
        : tr("reset dans \(h) h \(m) min", "resets in \(h)h \(m)m")
}

func shortDay(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(Lang.locale)) }

func monthName(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Lang.locale
    f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
    return f.string(from: d)
}

func durationText(_ t: TimeInterval) -> String {
    let m = Int(t / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(max(m, 1)) min"
}
