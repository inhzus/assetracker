import SwiftUI
import AsseCore

enum ProductKind: String, CaseIterable, Identifiable {
    case stock = "Stock / ETF"
    case fund = "Fund (场外)"
    var id: String { rawValue }
}

final class LotForm: ObservableObject {
    @Published var cost = ""
    @Published var amount = ""
    @Published var date = Date.now

    var costValue: Double? { Fmt.parse(cost).flatMap { $0 > 0 ? $0 : nil } }
    var amountValue: Double? { Fmt.parse(amount).flatMap { $0 > 0 ? $0 : nil } }
    var lot: Lot? {
        guard let c = costValue, let a = amountValue else { return nil }
        return Lot(date: date, costPerUnit: c, amount: a)
    }
}

struct LotFields: View {
    @ObservedObject var form: LotForm
    var body: some View {
        TextField("Cost per unit", text: $form.cost, prompt: Text("e.g. 1.2345"))
            .accessibilityIdentifier("costField")
        TextField("Total amount (¥)", text: $form.amount, prompt: Text("e.g. 10000"))
            .accessibilityIdentifier("amountField")
        if let c = form.costValue, let a = form.amountValue {
            LabeledContent("Units", value: Fmt.num(a / c))
        }
        DatePicker("Buy date", selection: $form.date, displayedComponents: .date)
    }
}

final class AddHoldingForm: ObservableObject {
    @Published var code = ""
    @Published var kind: ProductKind = .stock
    /// nil = auto-infer from code.
    @Published var exchange: Market? = nil
    let lot = LotForm()

    var trimmedCode: String { code.trimmingCharacters(in: .whitespaces) }
    var codeValid: Bool { trimmedCode.count == 6 && trimmedCode.allSatisfy(\.isASCII) && trimmedCode.allSatisfy(\.isNumber) }
    var market: Market {
        switch kind {
        case .fund: .fund
        case .stock: exchange ?? Market.inferExchange(for: trimmedCode)
        }
    }
}

struct AddHoldingSheet: View {
    let onSave: (String, Market, Lot) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = AddHoldingForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Holding").font(.title2.bold())
            Form {
                Picker("Type", selection: $form.kind) {
                    ForEach(ProductKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Code", text: $form.code, prompt: Text("6 digits, e.g. 600519"))
                    .accessibilityIdentifier("codeField")
                if form.kind == .stock {
                    Picker("Exchange", selection: $form.exchange) {
                        Text("Auto (\(Market.inferExchange(for: form.trimmedCode).displayName))").tag(Market?.none)
                        ForEach([Market.sh, .sz, .bj]) { Text($0.displayName).tag(Market?.some($0)) }
                    }
                }
                LotFields(form: form.lot)
            }
            .formStyle(.grouped)
            HStack {
                if !form.trimmedCode.isEmpty && !form.codeValid {
                    Text("Code must be 6 digits").foregroundStyle(.red).font(.caption)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    guard let lot = form.lot.lot else { return }
                    onSave(form.trimmedCode, form.market, lot)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!form.codeValid || form.lot.lot == nil)
                .accessibilityIdentifier("saveHolding")
            }
        }
        .padding(20)
        .frame(width: 440, height: 520)
        // LotForm is nested; forward its changes so validation re-evaluates.
        .onReceive(form.lot.objectWillChange) { form.objectWillChange.send() }
    }
}

struct AddLotSheet: View {
    let title: String
    let onSave: (Lot) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = LotForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            Form { LotFields(form: form) }.formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    guard let lot = form.lot else { return }
                    onSave(lot)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(form.lot == nil)
                .accessibilityIdentifier("saveLot")
            }
        }
        .padding(20)
        .frame(width: 420, height: 380)
    }
}
