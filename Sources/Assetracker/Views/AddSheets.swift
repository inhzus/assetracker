import SwiftUI
import AssetrackerCore

enum ProductKind: String, CaseIterable, Identifiable {
    case stock = "Stock / ETF"
    case fund = "Mutual Fund (场外)"
    var id: String { rawValue }
}

final class LotForm: ObservableObject {
    @Published var price = ""
    /// Total paid; entered for funds, which are bought by amount.
    @Published var amount = ""
    /// Shares bought; entered for stocks / ETFs, which are bought by the share.
    @Published var shares = ""
    @Published var date = Date.now
    /// Funds are entered by amount, stocks / ETFs by shares.
    @Published var isFund: Bool
    /// Preserved when editing so the stored lot is replaced, not duplicated.
    let id: UUID

    init(lot: Lot? = nil, isFund: Bool = false) {
        id = lot?.id ?? UUID()
        self.isFund = isFund
        if let lot {
            price = Fmt.plain(lot.price)
            amount = Fmt.plain(lot.cost)
            let q = lot.quantity
            shares = Fmt.plain(abs(q - q.rounded()) < 1e-6 ? q.rounded() : q)
            date = lot.date
        }
    }

    var priceValue: Double? { Fmt.parse(price).flatMap { $0 > 0 ? $0 : nil } }
    var sharesValue: Double? { Fmt.parse(shares).flatMap { $0 > 0 ? $0 : nil } }
    /// Entered amount for funds; price × shares for stocks / ETFs.
    var amountValue: Double? {
        if isFund { return Fmt.parse(amount).flatMap { $0 > 0 ? $0 : nil } }
        guard let p = priceValue, let n = sharesValue else { return nil }
        return p * n
    }
    var lot: Lot? {
        guard let p = priceValue, let a = amountValue else { return nil }
        return Lot(id: id, date: date, price: p, cost: a)
    }
}

struct LotFields: View {
    @ObservedObject var form: LotForm
    var body: some View {
        // Fund NAVs have 4 decimals; stock prices 2. Only affects the placeholder.
        TextField(form.isFund ? "Price per unit" : "Price per share", text: $form.price,
                  prompt: Text(form.isFund ? "e.g. 1.2345" : "e.g. 12.34"))
            .accessibilityIdentifier("costField")
        if form.isFund {
            TextField("Amount (¥)", text: $form.amount, prompt: Text("e.g. 10000"))
                .accessibilityIdentifier("amountField")
            LabeledContent("Units") {
                Text(form.priceValue.flatMap { c in form.amountValue.map { Fmt.num($0 / c) } } ?? "—")
                    .monospacedDigit()
            }
        } else {
            TextField("Shares", text: $form.shares, prompt: Text("e.g. 100"))
                .accessibilityIdentifier("sharesField")
            LabeledContent("Amount") {
                Text(form.amountValue.map { Fmt.money($0) } ?? "—").monospacedDigit()
            }
        }
        DatePicker("Purchase date", selection: $form.date, in: ...Date.now, displayedComponents: .date)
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
            Section("First purchase") { LotFields(form: form.lot) }
        }
        // LotForm is nested; forward its changes so validation re-evaluates.
        .onReceive(form.lot.objectWillChange) { form.objectWillChange.send() }
        .onChange(of: form.kind, initial: true) { form.lot.isFund = form.kind == .fund }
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
                Button("Use Latest Price") { form.lot.price = Fmt.plain(q.price) }
                    .controlSize(.small)
                    .help("Fill in the purchase price with the latest price")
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

/// Adds a new purchase (`initial == nil`) or edits an existing one.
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
        _form = StateObject(wrappedValue: LotForm(lot: initial, isFund: isFund))
    }

    var body: some View {
        SheetScaffold(title: title, confirm: isEditing ? "Save" : "Add",
                      canSave: form.lot != nil, saveID: "saveLot") {
            if let lot = form.lot { onSave(lot) }
        } fields: {
            LotFields(form: form)
        }
    }
}

// MARK: - DCA plans

extension DCAPlan {
    /// "Fri" for the plan's weekday.
    var weekdayName: String { Self.weekdayNames[(weekday - 1 + 7) % 7] }
    static var weekdayNames: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Fmt.locale
        return cal.shortStandaloneWeekdaySymbols  // Sunday first
    }

    var frequencyText: String { everyWeeks == 2 ? "Every other \(weekdayName)" : "Every \(weekdayName)" }
    func sizeText(isFund: Bool) -> String {
        sizeKind == .amount ? Fmt.money(size) : "\(Fmt.num(size)) \(isFund ? "units" : "shares")"
    }
    /// "Every other Fri · ¥500"
    func summary(isFund: Bool) -> String { "\(frequencyText) · \(sizeText(isFund: isFund))" }
}

final class DCAForm: ObservableObject {
    @Published var weekday = 6
    @Published var everyWeeks = 1
    @Published var sizeKind: DCAPlan.SizeKind = .amount
    @Published var size = ""
    @Published var nonTradingDay: DCAPlan.NonTradingDayRule = .nextTradingDay
    @Published var start = Date.now
    @Published var hasEnd = false
    @Published var end = Date.now
    /// Kept when editing so progress and purchases stay attached to the same plan.
    let original: DCAPlan?

    init(plan: DCAPlan? = nil, isFund: Bool = false) {
        original = plan
        // Stocks / ETFs are usually bought by the share.
        guard let plan else { sizeKind = isFund ? .amount : .quantity; return }
        weekday = plan.weekday
        everyWeeks = plan.everyWeeks
        sizeKind = plan.sizeKind
        size = Fmt.plain(plan.size)
        nonTradingDay = plan.nonTradingDay
        start = DayKey.date(plan.start) ?? .now
        if let e = plan.end.flatMap(DayKey.date) { hasEnd = true; end = e }
    }

    var sizeValue: Double? { Fmt.parse(size).flatMap { $0 > 0 ? $0 : nil } }

    var plan: DCAPlan? {
        guard let s = sizeValue else { return nil }
        let startKey = original?.start ?? DayKey.key(start)
        let endKey = hasEnd ? DayKey.key(end) : nil
        if let endKey, endKey < startKey { return nil }
        return DCAPlan(id: original?.id ?? UUID(), weekday: weekday, everyWeeks: everyWeeks,
                              sizeKind: sizeKind, size: s, nonTradingDay: nonTradingDay, start: startKey,
                              end: endKey, isPaused: original?.isPaused ?? false,
                              processedThrough: original?.processedThrough)
    }
}

/// Adds or edits a DCA plan.
struct DCASheet: View {
    let title: String
    let isFund: Bool
    let onSave: (DCAPlan) -> Void
    @StateObject private var form: DCAForm

    init(title: String, isFund: Bool, initial: DCAPlan? = nil, onSave: @escaping (DCAPlan) -> Void) {
        self.title = title
        self.isFund = isFund
        self.onSave = onSave
        _form = StateObject(wrappedValue: DCAForm(plan: initial, isFund: isFund))
    }

    var body: some View {
        SheetScaffold(title: title, confirm: form.original == nil ? "Add" : "Save",
                      canSave: form.plan != nil, saveID: "savePlan") {
            if let plan = form.plan { onSave(plan) }
        } fields: {
            Section {
                Picker("Repeat", selection: $form.everyWeeks) {
                    Text("Weekly").tag(1)
                    Text("Every 2 weeks").tag(2)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("planFrequency")
                Picker("On", selection: $form.weekday) {
                    // Monday first, like the calendar.
                    ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                        Text(Calendar(identifier: .gregorian).weekdaySymbols[d - 1]).tag(d)
                    }
                }
                .accessibilityIdentifier("planWeekday")
                Picker("Buy by", selection: $form.sizeKind) {
                    if isFund {
                        Text("Amount (¥)").tag(DCAPlan.SizeKind.amount)
                        Text("Units").tag(DCAPlan.SizeKind.quantity)
                    } else {
                        Text("Shares").tag(DCAPlan.SizeKind.quantity)
                        Text("Amount (¥)").tag(DCAPlan.SizeKind.amount)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("planSizeKind")
                TextField(form.sizeKind == .amount ? "Amount per purchase (¥)" : (isFund ? "Units per purchase" : "Shares per purchase"), text: $form.size,
                          prompt: Text(form.sizeKind == .amount ? "e.g. 500" : (isFund ? "e.g. 200" : "e.g. 100")))
                    .accessibilityIdentifier("planSizeField")
                Picker("If not a trading day", selection: $form.nonTradingDay) {
                    Text("Buy next trading day").tag(DCAPlan.NonTradingDayRule.nextTradingDay)
                    Text("Skip that period").tag(DCAPlan.NonTradingDayRule.skip)
                }
                .accessibilityIdentifier("planNonTradingDay")
            }
            Section {
                DatePicker("Start", selection: $form.start, displayedComponents: .date)
                    .disabled(form.original != nil)
                    .help(form.original != nil ? "The start date can't be changed once a plan exists"
                                                 : "A past date fills in the purchases since then")
                    .accessibilityIdentifier("planStart")
                Toggle("End date", isOn: $form.hasEnd)
                    .accessibilityIdentifier("planHasEnd")
                if form.hasEnd {
                    DatePicker("End", selection: $form.end, displayedComponents: .date)
                        .accessibilityIdentifier("planEnd")
                }
            } footer: {
                Text(footer).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .environment(\.locale, Fmt.locale)
        .environment(\.timeZone, DayKey.calendar.timeZone)
    }

    private var footer: String {
        guard let plan = form.plan else {
            return form.hasEnd && form.sizeValue != nil ? "The end date is before the start." : "Purchases use each day's closing price\(isFund ? " (NAV)" : "")."
        }
        let next = plan.nextDay.map { "next \(Fmt.dayTitle($0))" } ?? "no more purchases"
        let lots = !isFund && plan.sizeKind == .amount
            ? " Buys whole 100-share lots up to \(Fmt.money(plan.size)); skipped when one lot costs more." : ""
        return "\(plan.summary(isFund: isFund)) · \(next). Purchases are added once the day's close\(isFund ? " (NAV)" : "") is out.\(lots)"
    }
}
