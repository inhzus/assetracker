import SwiftUI
import AsseCore

final class DetailUIState: ObservableObject {
    @Published var confirmDelete = false
}

struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(QuoteBook.self) private var quotes
    let holding: Holding
    let onAddLot: () -> Void
    let onDelete: () -> Void
    @StateObject private var ui = DetailUIState()

    @ViewBuilder private var summary: some View {
        let q = quotes.quotes[holding.symbol]
        let p = PnL(lots: holding.lots, price: q?.price)
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            GridRow {
                Text(holding.market == .fund ? "NAV" : "Price").foregroundStyle(.secondary)
                Text("\(Fmt.num(p.price, digits: holding.market == .fund ? 4 : 2))  \(Fmt.percent(q?.changePercent))")
                    .foregroundStyle(Fmt.color(q?.changePercent))
            }
            if let q {
                GridRow { Text("As of").foregroundStyle(.secondary); Text(q.displayTime) }
            }
            GridRow { Text("Units").foregroundStyle(.secondary); Text(Fmt.num(p.shares)) }
            GridRow { Text("Avg cost").foregroundStyle(.secondary); Text(Fmt.num(p.avgCost, digits: 4)) }
            GridRow { Text("Invested").foregroundStyle(.secondary); Text("¥\(Fmt.num(p.invested))") }
            GridRow { Text("Value").foregroundStyle(.secondary); Text("¥\(Fmt.num(p.marketValue))") }
            GridRow {
                Text("P&L").foregroundStyle(.secondary)
                Text("\(Fmt.signed(p.pnl)) (\(Fmt.percent(p.pnlPercent)))")
                    .foregroundStyle(Fmt.color(p.pnl)).bold()
            }
        }
        .monospacedDigit()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(holding.name.isEmpty ? holding.code : holding.name).font(.title2.bold())
                Text("\(holding.symbol.uppercased()) · \(holding.market.displayName)")
                    .foregroundStyle(.secondary)
            }
            summary
            Text("Buys").font(.headline)
            List {
                ForEach(holding.lots.sorted { $0.date > $1.date }) { lot in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(lot.date.formatted(date: .abbreviated, time: .omitted))
                            Text("\(Fmt.num(lot.shares)) units").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("¥\(Fmt.num(lot.amount))")
                            Text("@ \(Fmt.num(lot.costPerUnit, digits: 4))").font(.caption).foregroundStyle(.secondary)
                        }
                        Button(role: .destructive) {
                            store.removeLot(lot.id, from: holding.id)
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Delete this buy")
                    }
                }
            }
            HStack {
                Button("Add Buy…", systemImage: "plus", action: onAddLot)
                    .accessibilityIdentifier("addLot")
                Spacer()
                Button("Delete Holding", role: .destructive) { ui.confirmDelete = true }
            }
        }
        .padding()
        .confirmationDialog("Delete \(holding.name.isEmpty ? holding.code : holding.name) and all its buys?",
                            isPresented: $ui.confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}
