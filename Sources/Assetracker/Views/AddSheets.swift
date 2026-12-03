import SwiftUI
import AssetrackerCore

enum ProductKind: String, CaseIterable, Identifiable {
    case stock = "Stock / ETF"
    case fund = "Fund (场外)"
    var id: String { rawValue }
}

final class LotForm: ObservableObject {
    @Published var cost = ""
    @Published var amount = ""
    @Published var date = Date.now
    /// Preserved when editing so the stored lot is replaced, not duplicated.
    let id: UUID

    init(lot: Lot? = nil) {
        id = lot?.id ?? UUID()
        if let lot {
            cost = Fmt.plain(lot.costPerUnit)
            amount = Fmt.plain(lot.amount)
            date = lot.date
        }
    }

    var costValue: Double? { Fmt.parse(cost).flatMap { $0 > 0 ? $0 : nil } }
    var amountValue: Double? { Fmt.parse(amount).flatMap { $0 > 0 ? $0 : nil } }
    var lot: Lot? {
        guard let c = costValue, let a = amountValue else { return nil }
        return Lot(id: id, date: date, costPerUnit: c, amount: a)
    }
}

struct LotFields: View {
    @ObservedObject var form: LotForm
    /// Fund NAVs have 4 decimals; stock prices 2. Only affects the placeholder.
    var isFund = false
    var body: some View {
        TextField("Cost per unit", text: $form.cost, prompt: Text(isFund ? "e.g. 1.2345" : "e.g. 12.34"))
            .accessibilityIdentifier("costField")
        TextField("Total amount (¥)", text: $form.amount, prompt: Text("e.g. 10000"))
            .accessibilityIdentifier("amountField")
        LabeledContent("Units") {
            Text(form.costValue.flatMap { c in form.amountValue.map { Fmt.num($0 / c) } } ?? "—")
                .monospacedDigit()
        }
        DatePicker("Buy date", selection: $form.date, in: ...Date.now, displayedComponents: .date)
            .environment(\.locale, Fmt.locale)
    }
}

/// Shared sheet chrome: title, grouped form, Cancel / confirm buttons.
private struct SheetScaffold<Fields: View>: View {
    let title: String
    let confirm: String
    let canSave: Bool
    let saveID: String
    let onSave: () -> Void
    @ViewBuilder let fields: Fields
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title2.bold()).padding([.horizontal, .top], 20)
            Form { fields }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(confirm) { onSave(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                    .accessibilityIdentifier(saveID)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 440)
    }
}

final class AddHoldingForm: ObservableObject {
    @Published var code = ""
    @Published var kind: ProductKind = .stock
    /// nil = auto-infer from code.
    @Published var exchange: Market? = nil
    let lot = LotForm()
    /// Result of looking up the code: nil = not looked up yet / in progress.
    @Published var lookup: Lookup?

    enum Lookup: Equatable {
        case found(Quote)
        case notFound
        case failed
    }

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
    @StateObject private var form = AddHoldingForm()

    var body: some View {
        SheetScaffold(title: "Add Holding", confirm: "Add",
                      canSave: form.codeValid && form.lot.lot != nil, saveID: "saveHolding") {
            if let lot = form.lot.lot { onSave(form.trimmedCode, form.market, lot) }
        } fields: {
            Section {
                Picker("Type", selection: $form.kind) {
                    ForEach(ProductKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                TextField("Code", text: $form.code, prompt: Text("6 digits, e.g. 600519"))
                    .accessibilityIdentifier("codeField")
                if !form.trimmedCode.isEmpty && !form.codeValid {
                    Text("Code must be 6 digits").font(.caption).foregroundStyle(.red)
                } else if form.codeValid {
                    lookupRow
                }
                if form.kind == .stock {
                    Picker("Exchange", selection: $form.exchange) {
                        Text(form.codeValid ? "Auto (\(Market.inferExchange(for: form.trimmedCode).displayName))" : "Auto")
                            .tag(Market?.none)
                        ForEach([Market.sh, .sz, .bj]) { Text($0.displayName).tag(Market?.some($0)) }
                    }
                }
            }
            Section("First buy") { LotFields(form: form.lot, isFund: form.kind == .fund) }
        }
        // LotForm is nested; forward its changes so validation re-evaluates.
        .onReceive(form.lot.objectWillChange) { form.objectWillChange.send() }
        .task(id: form.codeValid ? form.market.rawValue + form.trimmedCode : "") {
            form.lookup = nil
            guard form.codeValid else { return }
            let symbol = form.market.rawValue + form.trimmedCode
            try? await Task.sleep(for: .milliseconds(300))  // debounce typing
            guard !Task.isCancelled else { return }
            do {
                let quotes = try await GtimgQuoteAPI.fetch([symbol])
                guard !Task.isCancelled else { return }
                form.lookup = quotes[symbol].map { .found($0) } ?? .notFound
            } catch {
                if !Task.isCancelled { form.lookup = .failed }
            }
        }
    }

    @ViewBuilder private var lookupRow: some View {
        HStack(spacing: 6) {
            switch form.lookup {
            case nil:
                ProgressView().controlSize(.mini)
                Text("Looking up…").foregroundStyle(.secondary)
            case .found(let q):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(q.name).fontWeight(.medium)
                Spacer()
                Text(Fmt.num(q.price, digits: form.market == .fund ? 4 : 2)).monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Use as Cost") { form.lot.cost = Fmt.plain(q.price) }
                    .controlSize(.small)
                    .help("Fill in the cost per unit with the latest price")
                    .accessibilityIdentifier("useAsCost")
            case .notFound:
                Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
                Text(form.kind == .fund ? "No fund with this code" : "Not found on this exchange")
                    .foregroundStyle(.secondary)
            case .failed:
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.secondary)
                Text("Couldn't look up the code").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("codeLookup")
    }
}

/// Adds a new buy (`initial == nil`) or edits an existing one.
struct LotSheet: View {
    let title: String
    let isEditing: Bool
    let isFund: Bool
    let onSave: (Lot) -> Void
    @StateObject private var form: LotForm

    init(title: String, isFund: Bool = false, initial: Lot? = nil, onSave: @escaping (Lot) -> Void) {
        self.title = title
        self.isFund = isFund
        self.isEditing = initial != nil
        self.onSave = onSave
        _form = StateObject(wrappedValue: LotForm(lot: initial))
    }

    var body: some View {
        SheetScaffold(title: title, confirm: isEditing ? "Save" : "Add",
                      canSave: form.lot != nil, saveID: "saveLot") {
            if let lot = form.lot { onSave(lot) }
        } fields: {
            LotFields(form: form, isFund: isFund)
        }
    }
}
