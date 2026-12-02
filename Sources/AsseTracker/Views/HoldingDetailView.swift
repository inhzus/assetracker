import SwiftUI
import AsseCore

final class DetailUIState: ObservableObject {
    @Published var confirmDelete = false
}

struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    let holding: Holding
    let onAddLot: () -> Void
    let onDelete: () -> Void
    @StateObject private var ui = DetailUIState()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(holding.name.isEmpty ? holding.code : holding.name).font(.title2.bold())
                Text("\(holding.symbol.uppercased()) · \(holding.market.displayName)")
                    .foregroundStyle(.secondary)
            }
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
