import SwiftUI
import AssetrackerCore

/// Calendar of the current month with each trading day's earn/loss, for the portfolio or one holding.
struct MonthPnLView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(QuoteBook.self) private var quotes
    @Environment(HistoryBook.self) private var history
    @EnvironmentObject private var ui: UIState
    @StateObject private var local = LocalState()

    private final class LocalState: ObservableObject {
        @Published var dismissedError: String?
        @Published var selectedDay: String?
        /// First day of the month shown; nil = the current month.
        @Published var month: String?
    }

    private func shift(_ months: Int, from start: String) {
        guard let d = DayKey.date(start),
              let m = DayKey.calendar.date(byAdding: .month, value: months, to: d) else { return }
        let key = DayKey.monthStart(DayKey.key(m))
        local.month = key == DayKey.monthStart(DayKey.key(.now)) ? nil : key
        local.selectedDay = nil
    }

    private func name(_ h: Holding) -> String {
        h.name.isEmpty ? (quotes.quotes[h.symbol]?.name ?? h.code) : h.name
    }

    var body: some View {
        let today = DayKey.key(.now)
        let current = DayKey.monthStart(today)
        let start = local.month.flatMap { $0 < current ? $0 : nil } ?? current
        let end = DayKey.monthEnd(start)
        let isCurrent = start == current
        let byHolding = DailyPnL.byHolding(holdings: store.holdings, bars: history.bars, quotes: quotes.quotes,
                                           from: start, to: min(today, end))
        let scoped = ui.calendarScope.flatMap { id in store.holdings.first { $0.id == id } }
        let summary = scoped.map { byHolding[$0.id] ?? DailyPnL.Summary() } ?? DailyPnL.combine(byHolding.values)
        let daily = summary.days
        let maxAbs = daily.values.map { abs($0.pnl) }.max() ?? 0
        let selected = local.selectedDay.flatMap { $0 <= today && $0 >= start && $0 <= end ? $0 : nil }
            ?? (daily[today] != nil ? today : daily.keys.max())
        let symbols = Array(Set(store.holdings.map(\.symbol))).sorted()

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    HStack(spacing: 2) {
                        Button { shift(-1, from: start) } label: { Image(systemName: "chevron.left") }
                            .keyboardShortcut(.leftArrow, modifiers: .command)
                            .help("Previous month (⌘←)")
                            .accessibilityLabel("Previous month")
                            .accessibilityIdentifier("prevMonth")
                        Button { shift(1, from: start) } label: { Image(systemName: "chevron.right") }
                            .keyboardShortcut(.rightArrow, modifiers: .command)
                            .disabled(isCurrent)
                            .help("Next month (⌘→)")
                            .accessibilityLabel("Next month")
                            .accessibilityIdentifier("nextMonth")
                    }
                    .buttonStyle(.borderless)
                    .imageScale(.large)
                    Text(Self.monthTitle(start)).font(.title2.weight(.semibold))
                    Picker("Show", selection: $ui.calendarScope) {
                        Text("Portfolio").tag(Holding.ID?.none)
                        Divider()
                        ForEach(store.holdings) { h in
                            Text("\(name(h)) \(h.code)").tag(Optional(h.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    .help("Show the whole portfolio or a single holding")
                    .accessibilityIdentifier("calendarScope")
                    if !isCurrent {
                        Button("This Month") { local.month = nil; local.selectedDay = nil }
                            .accessibilityIdentifier("thisMonth")
                    }
                    if history.isLoading { ProgressView().controlSize(.small) }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Month P&L").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text(Fmt.signed(daily.isEmpty ? nil : summary.month.pnl))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Fmt.color(summary.month.pnl))
                        Text(Fmt.percent(daily.isEmpty ? nil : summary.month.percent))
                            .font(.callout)
                            .foregroundStyle(Fmt.color(summary.month.pnl))
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("monthPnL")
                }
                if let err = history.lastError, err != local.dismissedError {
                    ErrorBanner(message: err) { local.dismissedError = err }
                }
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Self.weekdaySymbols, id: \.self) { s in
                            Text(s).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(Self.weeks(start, end), id: \.self) { week in
                        GridRow {
                            ForEach(Array(week.enumerated()), id: \.offset) { col, key in
                                if let key {
                                    DayCell(key: key, entry: daily[key], isToday: key == today,
                                            isSelected: key == selected, isFuture: key > today,
                                            isWeekend: col >= 5, maxAbs: maxAbs)
                                        .onTapGesture { if key <= today { local.selectedDay = key } }
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, minHeight: 64)
                                }
                            }
                        }
                    }
                }
                if scoped == nil, let selected {
                    DayBreakdown(day: selected, total: daily[selected],
                                 rows: store.holdings.map { h in
                                     DayBreakdown.Row(id: h.id, name: name(h), code: h.code,
                                                      entry: byHolding[h.id]?.days[selected])
                                 },
                                 onSelect: { ui.calendarScope = $0 })
                }
            }
            .padding(16)
        }
        .task(id: "\(start)|\(symbols)") { await history.ensure(symbols, from: start) }
    }

    private static func monthTitle(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return key }
        var style = Date.FormatStyle.dateTime.year().month(.wide)
        style.timeZone = DayKey.calendar.timeZone
        return d.formatted(style)
    }

    /// Short weekday names starting on Monday, in the user's locale.
    private static var weekdaySymbols: [String] {
        let s = Calendar.current.veryShortStandaloneWeekdaySymbols // Sunday first
        return Array(s[1...] + s[..<1])
    }

    /// Rows of 7 day keys (Monday first), padded with nil outside the month.
    private static func weeks(_ start: String, _ end: String) -> [[String?]] {
        guard let first = DayKey.date(start) else { return [] }
        let lead = (DayKey.calendar.component(.weekday, from: first) + 5) % 7
        var cells: [String?] = Array(repeating: nil, count: lead) + DayKey.range(start, end).map(Optional.some)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}

private struct DayCell: View {
    let key: String
    let entry: DailyPnL.Entry?
    let isToday: Bool
    let isSelected: Bool
    let isFuture: Bool
    let isWeekend: Bool
    let maxAbs: Double

    var body: some View {
        let day = Int(key.suffix(2)) ?? 0
        VStack(alignment: .leading, spacing: 2) {
            Text("\(day)")
                .font(.caption.weight(isToday ? .bold : .regular))
                .foregroundStyle(isFuture || (isWeekend && entry == nil) ? .tertiary : .secondary)
            Spacer(minLength: 0)
            if let entry {
                Group {
                    Text(Fmt.signed(entry.pnl, digits: abs(entry.pnl) >= 10_000 ? 0 : 2))
                        .font(.callout.weight(.semibold))
                    Text(Fmt.percent(entry.percent))
                        .font(.caption)
                }
                .foregroundStyle(Fmt.color(entry.pnl))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
        .background(background, in: .rect(cornerRadius: 8))
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 1.5)
            } else if isSelected {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary, lineWidth: 2)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day-\(key)")
    }

    private var label: String {
        guard let entry else { return "\(key): no trading" }
        return "\(key): \(Fmt.signed(entry.pnl)) \(Fmt.percent(entry.percent))"
    }

    private var background: AnyShapeStyle {
        guard let entry, let tint = Fmt.tint(entry.pnl), maxAbs > 0 else {
            return isFuture || (isWeekend && entry == nil) ? AnyShapeStyle(.clear) : AnyShapeStyle(.quinary)
        }
        return AnyShapeStyle(tint.opacity(0.08 + 0.30 * min(1, abs(entry.pnl) / maxAbs)))
    }
}

/// Per-holding earn/loss for one day, under the portfolio calendar.
private struct DayBreakdown: View {
    struct Row: Identifiable {
        let id: Holding.ID
        let name: String
        let code: String
        let entry: DailyPnL.Entry?
    }

    let day: String
    let total: DailyPnL.Entry?
    let rows: [Row]
    let onSelect: (Holding.ID) -> Void

    var body: some View {
        let sorted = rows.sorted { a, b in
            switch (a.entry, b.entry) {
            case let (x?, y?): x.pnl > y.pnl
            case (.some, .none): true
            case (.none, .some): false
            case (.none, .none): a.name < b.name
            }
        }
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(Self.title(day)).font(.headline)
                Spacer()
                Text("Total").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Amounts(entry: total, bold: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dayTotal")
            Divider()
            ForEach(sorted) { r in
                Button { onSelect(r.id) } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.name).lineLimit(1)
                        Text(r.code).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Amounts(entry: r.entry, bold: false)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Show \(r.name)'s calendar")
                .accessibilityIdentifier("dayRow-\(r.code)")
                if r.id != sorted.last?.id { Divider().padding(.leading, 12) }
            }
        }
        .background(.quinary, in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dayBreakdown")
    }

    private static func title(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return key }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = DayKey.calendar.timeZone
        return d.formatted(style)
    }
}

private struct Amounts: View {
    let entry: DailyPnL.Entry?
    let bold: Bool
    var body: some View {
        HStack(spacing: 12) {
            Text(Fmt.signed(entry?.pnl)).fontWeight(bold ? .semibold : .regular)
                .frame(minWidth: 90, alignment: .trailing)
            Text(Fmt.percent(entry?.percent))
                .frame(minWidth: 64, alignment: .trailing)
        }
        .foregroundStyle(Fmt.color(entry?.pnl))
        .monospacedDigit()
        .lineLimit(1)
    }
}
