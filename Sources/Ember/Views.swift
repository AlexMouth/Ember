import Charts
import ServiceManagement
import SwiftUI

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

// MARK: - Shared

struct SourcesView: View {
    @EnvironmentObject var store: Store
    /// When given, each AI shows what it cost over it, with a bar to compare them.
    var period: Period? = nil
    var body: some View {
        let costs = Dictionary(uniqueKeysWithValues: store.all.providers.map { p in
            (p.id, period.map { store.totalCost(store.filtered($0.filter(provider: p.id))) } ?? 0)
        })
        let top = store.all.providers.filter { if case .active = $0.status { true } else { false } }
            .compactMap { costs[$0.id] }.max() ?? 0
        let list = VStack(alignment: .leading, spacing: 10) {
                Text(tr("IA détectées sur ce Mac", "AI tools found on this Mac")).font(.title3.weight(.semibold))
                ForEach(store.all.providers.filter { $0.status != .notInstalled }) { p in
                    HStack(alignment: .top, spacing: 12) {
                        ProviderIcon(id: p.id, symbol: p.symbol, size: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.name).font(.callout.weight(.semibold))
                            switch p.status {
                            case .active(let n):
                                HStack(spacing: 5) { Circle().fill(p.installed ? EmberTokens.Colors.success : .secondary).frame(width: 6, height: 6); Text(p.installed ? tr("Suivi actif · \(n) série\(n > 1 ? "s" : "")", "Tracking · \(n) series")
                                                                                                                                                         : tr("Historique conservé · \(n) série\(n > 1 ? "s" : "")", "History kept · \(n) series")) }
                                    .font(.caption).foregroundStyle(p.installed ? EmberTokens.Colors.success : .secondary)
                            case .detectedNoData(let r): Text(r).font(.caption).foregroundStyle(.secondary)
                            case .notInstalled: EmptyView()
                            }
                            if store.hidden.providers.contains(p.id) {
                                Text(tr("Masquée dans les réglages", "Hidden in Settings")).font(.caption).foregroundStyle(.secondary)
                            }
                            if let w = p.warning { WarningText(w) }
                            Text(tr("Lit : ", "Reads: ") + p.paths.joined(separator: " · ")).font(.caption2).foregroundStyle(.tertiary).lineLimit(2)
                            if period != nil, case .active = p.status, top > 0 {
                                shareBar((costs[p.id] ?? 0) / top, color(for: p.id)).padding(.top, 4)
                            }
                        }
                        Spacer()
                        if period != nil, case .active = p.status {
                            Text(money(costs[p.id] ?? 0)).font(.callout.weight(.semibold)).monospacedDigit()
                        }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).emberCard(radius: EmberTokens.cornerRadius)
                }
        }
        // In the window, the page already scrolls, is padded and has its background.
        if period != nil { return AnyView(list.frame(maxWidth: .infinity, alignment: .leading)) }
        return AnyView((SnapshotMode.on ? AnyView(list.padding(20)) : AnyView(ScrollView { list.padding(20) })).background(AmbientBackground(strength: 0.7)))
    }
}

/// Something went wrong, said in place.
struct WarningText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption).foregroundStyle(EmberTokens.Colors.warning)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Settings

final class LoginState: ObservableObject {
    @Published var enabled = SMAppService.mainApp.status == .enabled {
        didSet {
            guard enabled != (SMAppService.mainApp.status == .enabled) else { return }
            do { try enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { enabled = SMAppService.mainApp.status == .enabled }
        }
    }
}

/// `--snapshot` only draws pictures: no ScrollView (ImageRenderer cannot draw them), and prices are
/// neither downloaded nor saved.
enum SnapshotMode {
    static let on = CommandLine.arguments.contains("--snapshot")
    /// Window captures cannot draw glass, and its text comes out black: solid cards instead.
    @MainActor static var solidCards = false
}
