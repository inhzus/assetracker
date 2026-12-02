import SwiftUI
import AsseCore

final class UIState: ObservableObject {
    @Published var selection: Holding.ID?
    @Published var showAddHolding = false
    @Published var showAddLot = false
}

struct ContentView: View {
    @Environment(PortfolioStore.self) private var store
    @StateObject private var ui = UIState()

    var body: some View {
        HSplitView {
            HoldingListView(selection: $ui.selection)
                .frame(minWidth: 560)
            Group {
                if let id = ui.selection, let holding = store.holdings.first(where: { $0.id == id }) {
                    HoldingDetailView(holding: holding, onAddLot: { ui.showAddLot = true }) {
                        store.removeHolding(id)
                        ui.selection = nil
                    }
                } else {
                    Text("Select a holding to see its buys")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 320, idealWidth: 360)
        }
        .toolbar {
            ToolbarItem {
                Button { ui.showAddHolding = true } label: { Label("Add Holding", systemImage: "plus") }
                    .keyboardShortcut("n")
                    .help("Add a stock or fund")
                    .accessibilityIdentifier("addHolding")
            }
        }
        .sheet(isPresented: $ui.showAddHolding) {
            AddHoldingSheet { code, market, lot in
                ui.selection = store.addHolding(code: code, market: market, lot: lot)
            }
        }
        .sheet(isPresented: $ui.showAddLot) {
            if let id = ui.selection, let h = store.holdings.first(where: { $0.id == id }) {
                AddLotSheet(title: "Add Buy — \(h.name.isEmpty ? h.code : h.name)") { lot in
                    store.addLot(lot, to: id)
                }
            }
        }
        .alert("Error", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK") { store.lastError = nil }
        } message: {
            Text(store.lastError ?? "")
        }
    }
}
