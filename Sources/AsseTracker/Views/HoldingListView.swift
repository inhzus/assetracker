import SwiftUI
import AsseCore

struct HoldingRow: Identifiable {
    let holding: Holding
    let quote: Quote?
    let pnl: PnL
    var id: Holding.ID { holding.id }
    var name: String { holding.name.isEmpty ? (quote?.name ?? "—") : holding.name }
}

private struct Num: View {
    let text: String
    var color: Color = .primary
    var body: some View {
        Text(text).monospacedDigit().foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct HoldingListView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(QuoteBook.self) private var quotes
    @Binding var selection: Holding.ID?

    private var rows: [HoldingRow] {
        store.holdings.map { h in
            let q = quotes.quotes[h.symbol]
            return HoldingRow(holding: h, quote: q, pnl: PnL(lots: h.lots, price: q?.price))
        }
    }

    var body: some View {
        if store.holdings.isEmpty {
            ContentUnavailableView("No holdings yet", systemImage: "chart.line.uptrend.xyaxis",
                                   description: Text("Click + to add a stock or fund."))
        } else {
            let rows = rows
            VStack(spacing: 0) {
                Table(rows, selection: $selection) {
                    TableColumn("Name") { r in Text(r.name).lineLimit(1).help(r.name) }
                        .width(min: 90, ideal: 130)
                    TableColumn("Code") { r in Text(r.holding.symbol.uppercased()).monospaced() }
                        .width(80)
                    TableColumn("Price") { r in
                        Num(text: Fmt.num(r.pnl.price, digits: r.holding.market == .fund ? 4 : 2),
                            color: Fmt.color(r.quote?.changePercent))
                    }.width(min: 60, ideal: 75)
                    TableColumn("P&L ¥") { r in Num(text: Fmt.signed(r.pnl.pnl), color: Fmt.color(r.pnl.pnl)) }
                        .width(min: 70, ideal: 90)
                    TableColumn("P&L %") { r in Num(text: Fmt.percent(r.pnl.pnlPercent), color: Fmt.color(r.pnl.pnl)) }
                        .width(min: 60, ideal: 70)
                    TableColumn("Value") { r in Num(text: Fmt.num(r.pnl.marketValue)) }
                        .width(min: 70, ideal: 90)
                    TableColumn("Invested") { r in Num(text: Fmt.num(r.pnl.invested)) }
                        .width(min: 70, ideal: 90)
                    TableColumn("Units") { r in Num(text: Fmt.num(r.pnl.shares)) }
                        .width(min: 60, ideal: 80)
                    TableColumn("Avg Cost") { r in Num(text: Fmt.num(r.pnl.avgCost, digits: 4)) }
                        .width(min: 70, ideal: 85)
                }
                .accessibilityIdentifier("holdingsTable")
                Divider()
                TotalBar(items: rows.map(\.pnl))
            }
        }
    }
}

struct TotalBar: View {
    @Environment(QuoteBook.self) private var quotes
    let items: [PnL]

    var body: some View {
        let t = PnL.total(items)
        HStack(spacing: 24) {
            Group {
                if quotes.isLoading {
                    ProgressView().controlSize(.small)
                } else if let err = quotes.lastError {
                    Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else if let d = quotes.lastUpdated {
                    Text("Updated \(d.formatted(date: .omitted, time: .shortened))").foregroundStyle(.secondary)
                }
            }
            .font(.caption).lineLimit(1)
            Spacer()
            LabeledContent("Invested", value: Fmt.num(t.invested))
            LabeledContent("Value", value: Fmt.num(t.marketValue))
            LabeledContent("P&L") {
                Text("\(Fmt.signed(t.pnl)) (\(Fmt.percent(t.pnlPercent)))")
                    .foregroundStyle(Fmt.color(t.pnl)).bold()
            }
            .accessibilityIdentifier("totalPnL")
        }
        .monospacedDigit()
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
