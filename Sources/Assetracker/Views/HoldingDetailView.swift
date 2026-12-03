import SwiftUI
import AssetrackerCore

/// Details panel content for one holding: quote, position summary, and its buys.
struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    let row: HoldingRow
    /// Portfolio market value, for the weight row.
    let totalValue: Double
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
                    PriceChartView(holding: holding, quote: row.quote, avgCost: p.shares > 0 ? p.avgCost : nil)
                }

                Section("Position") {
                    LabeledContent("Market value", value: Fmt.money(p.marketValue))
                    LabeledContent("Invested", value: Fmt.money(p.invested))
                    LabeledContent("Units", value: Fmt.num(p.shares))
                    LabeledContent("Avg cost", value: Fmt.num(p.avgCost, digits: 4))
                    if totalValue > 0, let mv = p.marketValue {
                        LabeledContent("Weight", value: Fmt.share(mv / totalValue))
                    }
                }
                .monospacedDigit()

                Section {
                    ForEach(holding.lots.sorted { $0.date > $1.date }) { lot in
                        LotRow(lot: lot, price: p.price, digits: row.priceDigits)
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { onEditLot(lot) }
                            .contextMenu {
                                Button("Edit…", systemImage: "pencil") { onEditLot(lot) }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    store.removeLot(lot.id, from: holding.id)
                                }
                            }
                    }
                } header: {
                    Text("Buys (\(holding.lots.count))")
                } footer: {
                    Text("Double-click a buy to edit it.").font(.caption).foregroundStyle(.tertiary)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                        if let q = row.quote {
                            Text(holding.market == .fund ? "· NAV \(q.displayTime)" : "· \(q.displayTime)")
                                .font(.caption).foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .help(holding.market == .fund ? "NAV date" : "Quote time")
                        }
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
            HStack(spacing: 0) {
                HeaderStat(title: "P&L", value: Fmt.signed(row.pnl.pnl),
                           detail: Fmt.percent(row.pnl.pnlPercent), color: Fmt.color(row.pnl.pnl))
                Divider().padding(.vertical, 4)
                HeaderStat(title: "Today", value: Fmt.signed(row.pnl.dayChange),
                           detail: Fmt.percent(row.quote?.changePercent), color: Fmt.color(row.pnl.dayChange))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .background(.quinary, in: .rect(cornerRadius: 10))
            .padding(.top, 4)
        }
        .padding([.horizontal, .top], 16)
        .padding(.bottom, 4)
    }
}

private struct HeaderStat: View {
    let title: String
    let value: String
    let detail: String
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.headline)
                Text(detail).font(.caption)
            }
            .foregroundStyle(color)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

private struct LotRow: View {
    let lot: Lot
    /// Latest price, for this buy's own P&L.
    let price: Double?
    let digits: Int

    var body: some View {
        let pnl = price.map { lot.shares * $0 - lot.amount }
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lot.date.formatted(date: .abbreviated, time: .omitted))
                Text("\(Fmt.num(lot.shares)) units @ \(Fmt.num(lot.costPerUnit, digits: digits))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.money(lot.amount))
                Text("\(Fmt.signed(pnl)) (\(Fmt.percent(pnl.map { $0 / lot.amount })))")
                    .font(.caption)
                    .foregroundStyle(Fmt.tint(pnl) ?? .secondary)
            }
            .monospacedDigit()
        }
        .lineLimit(1)
        .help("Double-click to edit")
    }
}
