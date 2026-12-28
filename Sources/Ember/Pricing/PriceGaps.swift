import SwiftUI

/// Models whose price is unknown (counted as $0) or taken from a model of the same family.
struct PriceGaps: Equatable {
    var missing: [String] = []
    var approximate: [String] = []

    init(_ records: [UsageRecord], lookup: (String) -> PriceResult? = { Pricing.shared.lookup($0) }) {
        for model in Set(records.filter(\.needsPrice).map(\.model)).sorted() {
            if let found = lookup(model) {
                if found.approximate { approximate.append(model) }
            } else {
                missing.append(model)
            }
        }
    }

    var shortText: String {
        missing.count == 1 ? tr("Total incomplet : 1 modèle sans prix", "Incomplete total: 1 model has no price")
                           : tr("Total incomplet : \(missing.count) modèles sans prix", "Incomplete total: \(missing.count) models have no price")
    }
}

/// Says under the totals which models make them incomplete or approximate, with a way to set their price.
struct PriceNotice: View {
    let data: [UsageRecord]

    var body: some View {
        let gaps = PriceGaps(data)
        if !gaps.missing.isEmpty || !gaps.approximate.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if !gaps.missing.isEmpty {
                        Label(gaps.shortText + tr(", compté\(gaps.missing.count > 1 ? "s" : "") \(Currency.current.write("0")) (", ", counted as \(Currency.current.write("0")) (") + gaps.missing.joined(separator: ", ") + ").",
                              systemImage: "exclamationmark.triangle.fill").foregroundStyle(EmberTokens.Colors.warning)
                    }
                    if !gaps.approximate.isEmpty {
                        Label(tr("Prix approchés, d'après un modèle de la même famille : ", "Approximate prices, based on a model from the same family: ") + gaps.approximate.joined(separator: ", ") + ".",
                              systemImage: "equal.circle").foregroundStyle(EmberTokens.Colors.muted)
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(tr("Voir les prix", "See prices")) { AppDelegate.current?.showSettings(.data) }.emberSoft()
            }
            .padding(16).emberCard(radius: EmberTokens.cornerRadius)
        }
    }
}
