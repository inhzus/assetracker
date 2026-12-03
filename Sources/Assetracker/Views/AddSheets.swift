import SwiftUI
import AssetrackerCore

enum ProductKind: String, CaseIterable, Identifiable {
    case stock = "Stock / ETF"
    case fund = "Mutual Fund (场外)"
    var id: String { rawValue }
}

final class LotForm: ObservableObject {
    enum Entry: Hashable { case shares, amount }

    @Published var price = ""
    /// Total paid; the input when entering by amount.
    @Published var amount = ""
    /// Shares / units bought; the input when entering by quantity.
    @Published var shares = ""
    @Published var date = Date.now
    /// Which of `shares` / `amount` is typed in; the other is calculated.
    @Published var entry: Entry {
        didSet {
            // Carry the calculated value over so switching loses nothing.
            guard entry != oldValue else { return }
            if entry == .amount, let a = amountValue(for: oldValue) { amount = Fmt.plain(Self.tidy(a, 2)) }
            if entry == .shares, let q = quantity(for: oldValue) { shares = Fmt.plain(Self.tidy(q, 4)) }
        }
    }
    /// Only changes labels and the default entry: units vs shares.
    @Published var isFund: Bool
    /// Preserved when editing so the stored lot is replaced, not duplicated.
    let id: UUID

    init(lot: Lot? = nil, isFund: Bool = false) {
        id = lot?.id ?? UUID()
        self.isFund = isFund
        entry = Self.defaultEntry(isFund: isFund)
        if let lot {
            price = Fmt.plain(lot.price)
            amount = Fmt.plain(lot.cost)
            let q = lot.quantity
            shares = Fmt.plain(abs(q - q.rounded()) < 1e-6 ? q.rounded() : q)
            date = lot.date
        }
    }

    /// Funds are usually bought by amount, stocks / ETFs by the share.
    static func defaultEntry(isFund: Bool) -> Entry { isFund ? .amount : .shares }
    private static func tidy(_ v: Double, _ places: Double) -> Double {
        let f = pow(10, places)
        return (v * f).rounded() / f
    }

    var priceValue: Double? { Fmt.parse(price).flatMap { $0 > 0 ? $0 : nil } }
    private func positive(_ s: String) -> Double? { Fmt.parse(s).flatMap { $0 > 0 ? $0 : nil } }
    private func amountValue(for entry: Entry) -> Double? {
        if entry == .amount { return positive(amount) }
        guard let p = priceValue, let n = positive(shares) else { return nil }
        return p * n
    }
    private func quantity(for entry: Entry) -> Double? {
        if entry == .shares { return positive(shares) }
        guard let p = priceValue, let a = positive(amount) else { return nil }
        return a / p
    }
    /// Typed in, or price × shares.
    var amountValue: Double? { amountValue(for: entry) }
    /// Typed in, or amount ÷ price.
    var quantityValue: Double? { quantity(for: entry) }
    var lot: Lot? {
        guard let p = priceValue, let a = amountValue else { return nil }
        return Lot(id: id, date: date, price: p, cost: a)
    }
}

struct LotFields: View {
    @ObservedObject var form: LotForm
    var body: some View {
        let noun = form.isFund ? "Units" : "Shares"
        // Fund NAVs have 4 decimals; stock prices 2. Only affects the placeholder.
        TextField(form.isFund ? "Price per unit" : "Price per share", text: $form.price,
                  prompt: Text(form.isFund ? "e.g. 1.2345" : "e.g. 12.34"))
            .accessibilityIdentifier("costField")
        Picker("Enter by", selection: $form.entry) {
            Text(noun).tag(LotForm.Entry.shares)
            Text("Amount (¥)").tag(LotForm.Entry.amount)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("lotEntryKind")
        if form.entry == .amount {
            TextField("Amount (¥)", text: $form.amount, prompt: Text("e.g. 10000"))
                .accessibilityIdentifier("amountField")
            LabeledContent(noun) {
                Text(form.quantityValue.map { Fmt.num($0) } ?? "—").monospacedDigit()
            }
        } else {
            TextField(noun, text: $form.shares, prompt: Text(form.isFund ? "e.g. 1000" : "e.g. 100"))
                .accessibilityIdentifier("sharesField")
            LabeledContent("Amount") {
                Text(form.amountValue.map { Fmt.money($0) } ?? "—").monospacedDigit()
            }
        }
        DateField("Purchase date", date: $form.date, latest: .now)
            .accessibilityIdentifier("purchaseDate")
    }
}

/// A form row whose value is a date capsule; clicking it opens a graphical calendar in a popover.
struct DateField: View {
    let title: String
    @Binding var date: Date
    var latest: Date?
    @StateObject private var model = Model()
    @Environment(\.isEnabled) private var isEnabled

    private final class Model: ObservableObject {
        @Published var open = false
    }

    init(_ title: String, date: Binding<Date>, latest: Date? = nil) {
        self.title = title
        _date = date
        self.latest = latest
    }

    /// Closes the popover once a different day is picked (month paging doesn't change the date).
    private var pick: Binding<Date> {
        Binding(get: { date }, set: { new in
            let changed = !DayKey.calendar.isDate(new, inSameDayAs: date)
            date = new
            if changed { model.open = false }
        })
    }

    var body: some View {
        LabeledContent(title) {
            Button { model.open.toggle() } label: {
                Label(Fmt.date(date), systemImage: "calendar")
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(model.open ? AnyShapeStyle(Color.accentColor.opacity(0.18))
                                           : AnyShapeStyle(.quaternary.opacity(0.6)), in: .capsule)
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title): \(Fmt.date(date))")
            .popover(isPresented: $model.open, arrowEdge: .bottom) {
                VStack(spacing: 8) {
                    if let latest {
                        DatePicker(title, selection: pick, in: ...latest, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    } else {
                        DatePicker(title, selection: pick, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                    Button("Today") { pick.wrappedValue = .now; model.open = false }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                .labelsHidden()
                .focusEffectDisabled()
                .padding(12)
                .environment(\.locale, Fmt.locale)
                .environment(\.calendar, DayKey.calendar)  // Monday first, like the P&L calendar
                .environment(\.timeZone, DayKey.calendar.timeZone)
            }
        }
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
        .onChange(of: form.kind, initial: true) {
            form.lot.isFund = form.kind == .fund
            form.lot.entry = LotForm.defaultEntry(isFund: form.lot.isFund)
        }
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
    @Published var rounding: DCAPlan.Rounding = .exact
    @Published var lotSize = ""
    @Published var nonTradingDay: DCAPlan.NonTradingDayRule = .nextTradingDay
    @Published var start = Date.now
    @Published var hasEnd = false
    @Published var end = Date.now
    /// Kept when editing so progress and purchases stay attached to the same plan.
    let original: DCAPlan?

    init(plan: DCAPlan? = nil, isFund: Bool = false) {
        original = plan
        // Stocks / ETFs are usually bought by the share.
        guard let plan else {
            sizeKind = isFund ? .amount : .quantity
            // Stocks / ETFs default to whole board lots (一手); funds to the exact amount.
            rounding = isFund ? .exact : .down
            lotSize = Fmt.plain((isFund ? Market.fund : .sh).defaultLotSize)
            return
        }
        weekday = plan.weekday
        everyWeeks = plan.everyWeeks
        sizeKind = plan.sizeKind
        size = Fmt.plain(plan.size)
        rounding = plan.rounding
        lotSize = Fmt.plain(plan.lotSize)
        nonTradingDay = plan.nonTradingDay
        start = DayKey.date(plan.start) ?? .now
        if let e = plan.end.flatMap(DayKey.date) { hasEnd = true; end = e }
    }

    var sizeValue: Double? { Fmt.parse(size).flatMap { $0 > 0 ? $0 : nil } }
    var lotSizeValue: Double? { Fmt.parse(lotSize).flatMap { $0 > 0 ? $0 : nil } }
    /// Rounding only applies to amount-sized plans.
    var usesLots: Bool { sizeKind == .amount && rounding != .exact }

    var plan: DCAPlan? {
        guard let s = sizeValue else { return nil }
        if usesLots && lotSizeValue == nil { return nil }
        let startKey = original?.start ?? DayKey.key(start)
        let endKey = hasEnd ? DayKey.key(end) : nil
        if let endKey, endKey < startKey { return nil }
        return DCAPlan(id: original?.id ?? UUID(), weekday: weekday, everyWeeks: everyWeeks,
                              sizeKind: sizeKind, size: s, rounding: rounding,
                              lotSize: lotSizeValue ?? original?.lotSize ?? 100, nonTradingDay: nonTradingDay, start: startKey,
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
                if form.sizeKind == .amount {
                    Picker("Round to lots", selection: $form.rounding) {
                        Text("Down").tag(DCAPlan.Rounding.down)
                        Text("Nearest").tag(DCAPlan.Rounding.nearest)
                        Text("Exact").tag(DCAPlan.Rounding.exact)
                    }
                    .pickerStyle(.segmented)
                    .help("Down: whole lots within the amount. Nearest: closest whole number of lots. Exact: spend the exact amount.")
                    .accessibilityIdentifier("planRounding")
                    if form.rounding != .exact {
                        TextField(isFund ? "Lot size (units)" : "Lot size (shares)", text: $form.lotSize,
                                  prompt: Text(isFund ? "e.g. 1" : "e.g. 100"))
                            .accessibilityIdentifier("planLotSize")
                    }
                }
                Picker("If not a trading day", selection: $form.nonTradingDay) {
                    Text("Buy next trading day").tag(DCAPlan.NonTradingDayRule.nextTradingDay)
                    Text("Skip that period").tag(DCAPlan.NonTradingDayRule.skip)
                }
                .accessibilityIdentifier("planNonTradingDay")
            }
            Section {
                DateField("Start", date: $form.start)
                    .disabled(form.original != nil)
                    .help(form.original != nil ? "The start date can't be changed once a plan exists"
                                                 : "A past date fills in the purchases since then")
                    .accessibilityIdentifier("planStart")
                Toggle("End date", isOn: $form.hasEnd)
                    .accessibilityIdentifier("planHasEnd")
                if form.hasEnd {
                    DateField("End", date: $form.end)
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
            if form.sizeValue != nil && form.usesLots && form.lotSizeValue == nil { return "Enter a lot size." }
            return form.hasEnd && form.sizeValue != nil ? "The end date is before the start." : "Purchases use each day's closing price\(isFund ? " (NAV)" : "")."
        }
        let next = plan.nextDay.map { "next \(Fmt.dayTitle($0))" } ?? "no more purchases"
        let lot = "\(Fmt.plain(plan.lotSize))-\(isFund ? "unit" : "share") lots"
        let lots = switch (plan.sizeKind, plan.rounding) {
        case (.amount, .down): " Buys whole \(lot) up to \(Fmt.money(plan.size)); skipped when one lot costs more."
        case (.amount, .nearest): " Buys the nearest whole number of \(lot) to \(Fmt.money(plan.size)), which may go over; skipped when that is none."
        default: ""
        }
        return "\(plan.summary(isFund: isFund)) · \(next). Purchases are added once the day's close\(isFund ? " (NAV)" : "") is out.\(lots)"
    }
}
