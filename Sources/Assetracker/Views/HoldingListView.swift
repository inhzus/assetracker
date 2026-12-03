import AppKit
import SwiftUI
import AssetrackerCore

struct HoldingRow: Identifiable {
    let holding: Holding
    let quote: Quote?
    let pnl: PnL
    var id: Holding.ID { holding.id }
    var name: String { holding.name.isEmpty ? (quote?.name ?? holding.code) : holding.name }
    var priceDigits: Int { holding.market == .fund ? 4 : 2 }

    // Non-optional sort keys: rows without a quote sort below everything else.
    var priceKey: Double { pnl.price ?? -.infinity }
    var valueKey: Double { pnl.marketValue ?? -.infinity }
    var pnlKey: Double { pnl.pnl ?? -.infinity }
    var dayKey: Double { pnl.dayChange ?? -.infinity }
    var costBasisKey: Double { pnl.costBasis }
    var quantityKey: Double { pnl.quantity }
    var avgCostKey: Double { pnl.avgCost }

    @MainActor static func all(_ store: PortfolioStore, _ quotes: QuoteBook) -> [HoldingRow] {
        store.holdings.map { h in
            let q = quotes.quotes[h.symbol]
            return HoldingRow(holding: h, quote: q, pnl: PnL(lots: h.lots, price: q?.price, changePercent: q?.changePercent))
        }
    }
}

struct HoldingListView: View {
    @EnvironmentObject private var ui: UIState
    let rows: [HoldingRow]
    /// Portfolio market value, for the Weight column.
    let totalValue: Double
    let onAddLot: (Holding.ID) -> Void
    let onCopyCode: (Holding.ID) -> Void
    let onDelete: (Holding.ID) -> Void

    static let columnIDs = ["holding", "price", "today", "value", "pnl", "weight", "invested", "units", "avgCost"]

    var body: some View {
        Table(rows, selection: $ui.selection, sortOrder: $ui.sortOrder, columnCustomization: $ui.columns) {
            TableColumn("Holding", value: \.name) { r in
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.name).fontWeight(.medium).lineLimit(1).help(r.name)
                    Text("\(r.holding.code) · \(r.holding.market.displayName)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .width(min: 140, ideal: 180)
            .customizationID("holding")
            .disabledCustomizationBehavior(.visibility)

            TableColumn(Text("Price\nAvg Cost").font(.caption), value: \.priceKey) { r in
                StackedNum(top: Fmt.num(r.pnl.price, digits: r.priceDigits),
                           bottom: Fmt.num(r.pnl.avgCost, digits: r.priceDigits))
                    .help("Latest price / your average cost")
            }
            .width(min: 58, ideal: 74)
            .customizationID("price")
            .alignment(.numeric)

            TableColumn("Day P&L", value: \.dayKey) { r in
                StackedNum(top: Fmt.signed(r.pnl.dayChange), topColor: Fmt.color(r.pnl.dayChange),
                           bottom: Fmt.percent(r.quote?.changePercent),
                           bottomColor: Fmt.tint(r.quote?.changePercent) ?? .secondary)
                    .help("Today's change in value")
            }
            .width(min: 70, ideal: 76)
            .customizationID("today")
            .alignment(.numeric)

            TableColumn(Text("Value\nCost Basis").font(.caption), value: \.valueKey) { r in
                StackedNum(top: Fmt.num(r.pnl.marketValue), bottom: Fmt.num(r.pnl.costBasis))
                    .help("Market value / cost basis")
            }
            .width(min: 80, ideal: 88)
            .customizationID("value")
            .alignment(.numeric)

            TableColumn("P&L", value: \.pnlKey) { r in
                StackedNum(top: Fmt.signed(r.pnl.pnl), topColor: Fmt.color(r.pnl.pnl), bold: true,
                           bottom: Fmt.percent(r.pnl.pnlPercent),
                           bottomColor: Fmt.tint(r.pnl.pnl) ?? .secondary)
            }
            .width(min: 80, ideal: 88)
            .customizationID("pnl")
            .alignment(.numeric)

            TableColumn("Weight", value: \.valueKey) { r in
                WeightCell(share: totalValue > 0 ? r.pnl.marketValue.map { $0 / totalValue } : nil)
                    .help("Share of portfolio market value")
            }
            .width(min: 52, ideal: 56)
            .customizationID("weight")
            .alignment(.numeric)

            TableColumn("Cost Basis", value: \.costBasisKey) { r in StackedNum(top: Fmt.num(r.pnl.costBasis)) }
                .width(min: 80, ideal: 100)
                .customizationID("invested")
                .alignment(.numeric)
                .defaultVisibility(.hidden)

            TableColumn("Quantity", value: \.quantityKey) { r in StackedNum(top: Fmt.num(r.pnl.quantity)) }
                .width(min: 64, ideal: 90)
                .customizationID("units")
                .alignment(.numeric)
                .defaultVisibility(.hidden)

            TableColumn("Avg Cost", value: \.avgCostKey) { r in StackedNum(top: Fmt.num(r.pnl.avgCost, digits: r.priceDigits)) }
                .width(min: 64, ideal: 90)
                .customizationID("avgCost")
                .alignment(.numeric)
                .defaultVisibility(.hidden)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .contextMenu(forSelectionType: Holding.ID.self) { ids in
            if let id = ids.first, ids.count == 1 {
                Button("Add Purchase…", systemImage: "plus") { onAddLot(id) }
                Button("Copy Code", systemImage: "doc.on.doc") { onCopyCode(id) }
                Divider()
                Button("Delete Holding…", systemImage: "trash", role: .destructive) { onDelete(id) }
            }
        } primaryAction: { ids in
            if ids.count == 1 { ui.showInspector = true }
        }
        .onDeleteCommand { if let id = ui.selection { onDelete(id) } }
        .accessibilityIdentifier("holdingsTable")
        .background(TableHeaderHeight(height: 34))
    }
}

/// SwiftUI's Table has a single-line header; this makes the backing NSTableView's header tall enough for the
/// two-line titles of the stacked columns.
private struct TableHeaderHeight: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { Probe(height: height) }
    func updateNSView(_ view: NSView, context: Context) { (view as? Probe)?.apply() }

    private final class Probe: NSView {
        let height: CGFloat
        init(height: CGFloat) { self.height = height; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        func apply() {
            // The table is a sibling, so look under the nearest ancestor that contains one.
            var node = superview
            while let n = node, Self.table(in: n) == nil { node = n.superview }
            guard let table = node.flatMap(Self.table(in:)), let header = table.headerView,
                  header.frame.height != height else { return }
            header.frame.size.height = height
            table.enclosingScrollView?.tile()
        }

        private static func table(in view: NSView) -> NSTableView? {
            if let t = view as? NSTableView { return t }
            for sub in view.subviews { if let t = table(in: sub) { return t } }
            return nil
        }
    }
}

/// Portfolio weight as a percentage over a thin allocation bar.
private struct WeightCell: View {
    let share: Double?
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        // Same two-line rhythm as StackedNum: the value on the first line, the bar where the caption line sits.
        VStack(alignment: .trailing, spacing: 1) {
            Text(share.map(Fmt.share) ?? "—").monospacedDigit()
            Capsule()
                .fill(.quaternary)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule()
                            .fill(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.accentColor))
                            .frame(width: g.size.width * min(1, max(0, share ?? 0)))
                    }
                }
                .frame(maxWidth: 64)
                .frame(height: 14)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
