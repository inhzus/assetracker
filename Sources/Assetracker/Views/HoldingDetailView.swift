import SwiftUI
import AssetrackerCore

/// Details panel content for one holding: quote, position summary, price chart and its buys.
/// Everything scrolls together, with the position numbers above the chart so they're visible without scrolling.
struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    let row: HoldingRow
    /// Portfolio market value, for the weight stat.
    let totalValue: Double
    let onAddLot: () -> Void
    let onEditLot: (Lot) -> Void
    let onCopyCode: () -> Void
    let onDelete: () -> Void

    @AppStorage("priceChartRange") private var range: ChartRange = .all
    @StateObject private var local = LocalState()
    private final class LocalState: ObservableObject {
        @Published var pendingDelete: Lot?
    }

    private var holding: Holding { row.holding }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                stats
                chart
                buys
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            "Delete this buy?",
            isPresented: Binding(get: { local.pendingDelete != nil }, set: { if !$0 { local.pendingDelete = nil } }),
            presenting: local.pendingDelete
        ) { lot in
            Button("Delete", role: .destructive) { store.removeLot(lot.id, from: holding.id) }
        } message: { lot in
            Text("\(Fmt.date(lot.date)) · \(Fmt.money(lot.amount)). This can't be undone.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(row.name).font(.title2.bold()).lineLimit(2)
                HStack(spacing: 6) {
                    Text(holding.symbol.uppercased())
                        .font(.caption.monospaced().weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                    Text(holding.market.displayName).font(.caption).foregroundStyle(.secondary)
                }
                if let q = row.quote {
                    Text(holding.market == .fund ? "NAV \(q.displayTime)" : q.displayTime)
                        .font(.caption).foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help(holding.market == .fund ? "NAV date" : "Quote time")
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.num(row.pnl.price, digits: row.priceDigits))
                    .font(.largeTitle.weight(.semibold)).monospacedDigit()
                    .lineLimit(1)
                ChangePill(value: row.quote?.changePercent)
            }
            Menu {
                Button("Add Buy…", systemImage: "plus", action: onAddLot)
                Button("Copy Code", systemImage: "doc.on.doc", action: onCopyCode)
                Divider()
                Button("Delete Holding…", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis.circle").imageScale(.large)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions")
        }
    }

    private var stats: some View {
        let p = row.pnl
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                Stat(title: "P&L", value: Fmt.signed(p.pnl), detail: Fmt.percent(p.pnlPercent),
                     color: Fmt.color(p.pnl), prominent: true)
                    .accessibilityIdentifier("holdingPnL")
                Stat(title: "Today", value: Fmt.signed(p.dayChange), detail: Fmt.percent(row.quote?.changePercent),
                     color: Fmt.color(p.dayChange), prominent: true)
                Stat(title: "Market value", value: Fmt.money(p.marketValue), prominent: true)
            }
            Divider()
            HStack(alignment: .top, spacing: 12) {
                Stat(title: "Invested", value: Fmt.money(p.invested))
                Stat(title: "Weight", value: totalValue > 0 ? p.marketValue.map { Fmt.share($0 / totalValue) } ?? "—" : "—")
                Stat(title: "Units", value: Fmt.num(p.shares))
                Stat(title: "Avg cost", value: Fmt.num(p.avgCost, digits: row.priceDigits))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 12))
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(range.title)
                Spacer()
                Picker("Range", selection: $range) {
                    ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("Chart time range")
                .accessibilityIdentifier("chartRange")
            }
            PriceChartView(holding: holding, quote: row.quote, range: range,
                           avgCost: row.pnl.shares > 0 ? row.pnl.avgCost : nil)
                .padding(12)
                .background(.quinary, in: .rect(cornerRadius: 12))
        }
    }

    private var buys: some View {
        let lots = holding.lots.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle("Buys (\(lots.count))")
                Spacer()
                Button(action: onAddLot) { Label("Add Buy", systemImage: "plus") }
                    .controlSize(.small)
                    .help("Add a buy (records another purchase of this holding)")
                    .accessibilityIdentifier("addLot")
            }
            ViewThatFits(in: .horizontal) {
                lotTable(lots)
                lotList(lots)
            }
            .background(.quinary, in: .rect(cornerRadius: 12))
            Text("Double-click a buy to edit it, or right-click for more.")
                .font(.caption).foregroundStyle(.tertiary)
        }
    }
}

extension HoldingDetailView {
    private func lotActions(_ lot: Lot) -> some View {
        Group {
            Button("Edit…", systemImage: "pencil") { onEditLot(lot) }
            Button("Delete…", systemImage: "trash", role: .destructive) { local.pendingDelete = lot }
        }
    }

    /// One line per buy in aligned columns; used when the panel is wide enough.
    private func lotTable(_ lots: [Lot]) -> some View {
        let price = row.pnl.price, digits = row.priceDigits
        return Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                Text("Units")
                Text("Cost/unit")
                Text("Amount")
                Text("P&L")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            Divider()
            ForEach(lots) { lot in
                let pnl = price.map { lot.shares * $0 - lot.amount }
                GridRow {
                    Text(Fmt.date(lot.date)).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Fmt.num(lot.shares))
                    Text(Fmt.num(lot.costPerUnit, digits: digits))
                    Text(Fmt.money(lot.amount))
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Fmt.signed(pnl))
                        Text(Fmt.percent(pnl.map { $0 / lot.amount })).font(.caption)
                    }
                    .foregroundStyle(Fmt.tint(pnl) ?? .secondary)
                }
                .padding(.vertical, 6)
                .contentShape(.rect)
                .onTapGesture(count: 2) { onEditLot(lot) }
                .contextMenu { lotActions(lot) }
                .help("Double-click to edit")
                if lot.id != lots.last?.id { Divider() }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
    }

    /// Two-line rows; fallback when the panel is dragged narrow.
    private func lotList(_ lots: [Lot]) -> some View {
        VStack(spacing: 0) {
            ForEach(lots) { lot in
                LotRow(lot: lot, price: row.pnl.price, digits: row.priceDigits)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { onEditLot(lot) }
                    .contextMenu { lotActions(lot) }
                if lot.id != lots.last?.id { Divider().padding(.leading, 12) }
            }
        }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

private struct Stat: View {
    let title: String
    let value: String
    var detail: String? = nil
    var color: Color = .primary
    var prominent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(prominent ? .title3.weight(.semibold) : .callout)
                if let detail { Text(detail).font(.caption) }
            }
            .foregroundStyle(color)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                Text(Fmt.date(lot.date))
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
