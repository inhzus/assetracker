import SwiftUI
import AsseCore

struct HoldingRow: Identifiable {
    let holding: Holding
    let pnl: PnL
    var id: Holding.ID { holding.id }
}

struct HoldingListView: View {
    @Environment(PortfolioStore.self) private var store
    @Binding var selection: Holding.ID?

    private var rows: [HoldingRow] {
        store.holdings.map { HoldingRow(holding: $0, pnl: PnL(lots: $0.lots, price: nil)) }
    }

    var body: some View {
        if store.holdings.isEmpty {
            ContentUnavailableView("No holdings yet", systemImage: "chart.line.uptrend.xyaxis",
                                   description: Text("Click + to add a stock or fund."))
        } else {
            Table(rows, selection: $selection) {
                TableColumn("Name") { r in
                    Text(r.holding.name.isEmpty ? "—" : r.holding.name)
                }
                TableColumn("Code") { r in
                    Text(r.holding.symbol.uppercased()).monospaced()
                }.width(90)
                TableColumn("Shares") { r in
                    Text(Fmt.num(r.pnl.shares)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                TableColumn("Avg Cost") { r in
                    Text(Fmt.num(r.pnl.avgCost, digits: 4)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                TableColumn("Invested") { r in
                    Text(Fmt.num(r.pnl.invested)).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .accessibilityIdentifier("holdingsTable")
        }
    }
}
