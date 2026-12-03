import SwiftUI
import AssetrackerCore

/// Details panel content for one holding: quote, position summary, and its buys.
struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    let row: HoldingRow
    let onAddLot: () -> Void
    let onEditLot: (Lot) -> Void
    let onCopyCode: () -> Void
    let onDelete: () -> Void

    private var holding: Holding { row.holding }

    var body: some View {
        let p = row.pnl
        VStack(spacing: 0) {
            header
            Form {
                Section("Price") {
                    PriceChartView(holding: holding, quote: row.quote)
                }

                Section("Position") {
                    LabeledContent("Units", value: Fmt.num(p.shares))
                    LabeledContent("Avg cost", value: Fmt.num(p.avgCost, digits: 4))
                    LabeledContent("Invested", value: Fmt.money(p.invested))
                    LabeledContent("Market value", value: Fmt.money(p.marketValue))
                    LabeledContent("P&L") {
                        Text("\(Fmt.signed(p.pnl))  \(Fmt.percent(p.pnlPercent))")
                            .foregroundStyle(Fmt.color(p.pnl)).fontWeight(.semibold)
                    }
                    LabeledContent("Today") {
                        Text(Fmt.signed(p.dayChange)).foregroundStyle(Fmt.color(p.dayChange))
                    }
                }
                .monospacedDigit()

                Section("Buys (\(holding.lots.count))") {
                    ForEach(holding.lots.sorted { $0.date > $1.date }) { lot in
                        LotRow(lot: lot)
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { onEditLot(lot) }
                            .contextMenu {
                                Button("Edit…", systemImage: "pencil") { onEditLot(lot) }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    store.removeLot(lot.id, from: holding.id)
                                }
                            }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Add Buy…", systemImage: "plus", action: onAddLot)
                    .accessibilityIdentifier("addLot")
                Spacer()
            }
            .padding(10)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name).font(.title2.bold()).lineLimit(2)
                    HStack(spacing: 6) {
                        Text(holding.symbol.uppercased())
                            .font(.caption.monospaced().weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                        Text(holding.market.displayName).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Menu {
                    Button("Add Buy…", systemImage: "plus", action: onAddLot)
                    Button("Copy Code", systemImage: "doc.on.doc", action: onCopyCode)
                    Divider()
                    Button("Delete Holding…", systemImage: "trash", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More actions")
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Fmt.num(row.pnl.price, digits: row.priceDigits))
                    .font(.title.weight(.semibold)).monospacedDigit()
                ChangePill(value: row.quote?.changePercent)
                Spacer()
            }
            if let q = row.quote {
                Text("\(holding.market == .fund ? "NAV as of" : "As of") \(q.displayTime)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding([.horizontal, .top], 16)
        .padding(.bottom, 4)
    }
}

private struct LotRow: View {
    let lot: Lot
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(lot.date.formatted(date: .abbreviated, time: .omitted))
                Text("\(Fmt.num(lot.shares)) units @ \(Fmt.num(lot.costPerUnit, digits: 4))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Fmt.money(lot.amount)).monospacedDigit()
        }
    }
}
