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
        @Published var showMonthPicker = false
    }

    /// First day of the month shown; reads state directly so keyboard shortcuts never act on a stale month.
    private var shownStart: String {
        let current = DayKey.monthStart(DayKey.key(.now))
        return local.month.flatMap { $0 < current ? $0 : nil } ?? current
    }

    private func shift(_ months: Int) {
        let current = DayKey.monthStart(DayKey.key(.now))
        guard let d = DayKey.date(shownStart),
              let m = DayKey.calendar.date(byAdding: .month, value: months, to: d) else { return }
        let key = DayKey.monthStart(DayKey.key(m))
        guard key <= current else { return }
        local.month = key == current ? nil : key
        local.selectedDay = nil
    }

    private func name(_ h: Holding) -> String {
        h.name.isEmpty ? (quotes.quotes[h.symbol]?.name ?? h.code) : h.name
    }

    var body: some View {
        let today = DayKey.key(.now)
        let current = DayKey.monthStart(today)
        let start = shownStart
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
            VStack(alignment: .leading, spacing: 14) {
                // Scope menu shares the title row when there's room, otherwise drops below it.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        titleRow(start: start, current: current)
                        Spacer(minLength: 8)
                        scopePicker
                        nav(start: start, isCurrent: isCurrent)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            titleRow(start: start, current: current)
                            Spacer(minLength: 8)
                            nav(start: start, isCurrent: isCurrent)
                        }
                        scopePicker
                    }
                }
                .background { shortcuts }
                if let err = history.lastError, err != local.dismissedError {
                    ErrorBanner(message: err) { local.dismissedError = err }
                }
                // Calendar and side panel next to each other when there's room, stacked otherwise.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        grid(start: start, end: end, today: today, daily: daily, maxAbs: maxAbs, selected: selected)
                            .frame(minWidth: 480)
                        side(summary: summary, scoped: scoped, byHolding: byHolding, selected: selected)
                            .frame(width: 300)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        grid(start: start, end: end, today: today, daily: daily, maxAbs: maxAbs, selected: selected)
                        side(summary: summary, scoped: scoped, byHolding: byHolding, selected: selected)
                    }
                }
            }
            .padding(16)
        }
        .task(id: "\(start)|\(symbols)") { await history.ensure(symbols, from: start) }
    }

    private func grid(start: String, end: String, today: String, daily: [String: DailyPnL.Entry],
                      maxAbs: Double, selected: String?) -> some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                ForEach(Array(Fmt.weekdaySymbols.enumerated()), id: \.offset) { i, s in
                    Text(s).font(.caption.weight(.medium))
                        .foregroundStyle(i >= 5 ? .tertiary : .secondary)
                        .frame(maxWidth: i >= 5 ? Self.weekendWidth : .infinity)
                }
            }
            ForEach(Self.weeks(start, end), id: \.self) { week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { col, key in
                        if let key {
                            DayCell(key: key, entry: daily[key], isToday: key == today,
                                    isSelected: key == selected, isFuture: key > today,
                                    isWeekend: col >= 5, maxAbs: maxAbs)
                                .frame(maxWidth: col >= 5 ? Self.weekendWidth : .infinity)
                                .onTapGesture { if key <= today { local.selectedDay = key } }
                        } else {
                            Color.clear.frame(maxWidth: col >= 5 ? Self.weekendWidth : .infinity,
                                              minHeight: DayCell.height)
                        }
                    }
                }
            }
        }
        // Keep rows at their natural height; otherwise they stretch to the side panel's height.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func titleRow(start: String, current: String) -> some View {
        HStack(spacing: 8) {
            Button { local.showMonthPicker.toggle() } label: {
                HStack(spacing: 6) {
                    Text(Fmt.monthTitle(start)).font(.title2.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(local.showMonthPicker ? 180 : 0))
                }
                .fixedSize()
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Choose a month")
            .accessibilityIdentifier("monthTitle")
            .popover(isPresented: $local.showMonthPicker, attachmentAnchor: .point(.bottomTrailing), arrowEdge: .bottom) {
                MonthPicker(shown: start, current: current) { key in
                    local.month = key == current ? nil : key
                    local.selectedDay = nil
                    local.showMonthPicker = false
                }
            }
            if history.isLoading { ProgressView().controlSize(.small) }
        }
    }

    /// Previous / Today / Next in one glass capsule.
    private func nav(start: String, isCurrent: Bool) -> some View {
        HStack(spacing: 0) {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 22, height: 18)
            }
            .help("Previous month (⌘←)")
            .accessibilityLabel("Previous month")
            .accessibilityIdentifier("prevMonth")
            Divider().frame(height: 14)
            Button("Today") { local.month = nil; local.selectedDay = nil }
                .padding(.horizontal, 4)
                .disabled(isCurrent && local.selectedDay == nil)
                .help("Jump to the current month")
                .accessibilityIdentifier("thisMonth")
            Divider().frame(height: 14)
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 22, height: 18)
            }
            .disabled(isCurrent)
            .help("Next month (⌘→)")
            .accessibilityLabel("Next month")
            .accessibilityIdentifier("nextMonth")
        }
        .buttonStyle(.borderless)
        .fontWeight(.medium)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .fixedSize()
    }

    /// ⌘← / ⌘→ live on hidden buttons so they're registered once, whichever header layout is shown.
    private var shortcuts: some View {
        HStack(spacing: 0) {
            Button("Previous month") { shift(-1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Next month") { shift(1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var scopePicker: some View {
        let scoped = ui.calendarScope.flatMap { id in store.holdings.first { $0.id == id } }
        return Menu {
            Picker("Show", selection: $ui.calendarScope) {
                Label("Whole Portfolio", systemImage: "chart.pie").tag(Holding.ID?.none)
                Divider()
                ForEach(store.holdings) { h in
                    Text("\(name(h)) · \(h.code)").tag(Optional(h.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(scoped.map { "\(name($0)) · \($0.code)" } ?? "Whole Portfolio",
                  systemImage: scoped == nil ? "chart.pie" : "chart.line.uptrend.xyaxis")
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .menuIndicator(.visible)
        .buttonStyle(.glass)
        .frame(maxWidth: 260)
        .fixedSize(horizontal: false, vertical: true)
        .help("Show the whole portfolio or a single holding")
        .accessibilityIdentifier("calendarScope")
    }

    @ViewBuilder
    private func side(summary: DailyPnL.Summary, scoped: Holding?, byHolding: [UUID: DailyPnL.Summary],
                      selected: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MonthStats(summary: summary)
            if let selected {
                if scoped == nil {
                    DayBreakdown(day: selected, total: summary.days[selected],
                                 rows: store.holdings.map { h in
                                     DayBreakdown.Row(id: h.id, name: name(h), code: h.code,
                                                      entry: byHolding[h.id]?.days[selected])
                                 },
                                 onSelect: { ui.calendarScope = $0 })
                } else {
                    DayBreakdown(day: selected, total: summary.days[selected], rows: [], onSelect: { _ in })
                }
            }
        }
    }

    /// Markets are closed on weekends, so those columns get just enough room for the date (or an odd entry).
    private static let weekendWidth: CGFloat = 64

    /// Rows of 7 day keys (Monday first), padded with nil outside the month.
    private static func weeks(_ start: String, _ end: String) -> [[String?]] {
        guard let first = DayKey.date(start) else { return [] }
        let lead = (DayKey.calendar.component(.weekday, from: first) + 5) % 7
        var cells: [String?] = Array(repeating: nil, count: lead) + DayKey.range(start, end).map(Optional.some)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}

/// Year stepper over a 4×3 grid of months; months after the current one are disabled.
private struct MonthPicker: View {
    let shown: String
    let current: String
    let onPick: (String) -> Void
    @StateObject private var model: Model

    private final class Model: ObservableObject {
        @Published var year: Int
        init(year: Int) { self.year = year }
    }

    init(shown: String, current: String, onPick: @escaping (String) -> Void) {
        self.shown = shown
        self.current = current
        self.onPick = onPick
        _model = StateObject(wrappedValue: Model(year: Int(shown.prefix(4)) ?? 2000))
    }

    private static let names: [String] = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Fmt.locale
        return cal.shortStandaloneMonthSymbols
    }()

    private var year: Int {
        get { model.year }
        nonmutating set { model.year = newValue }
    }

    var body: some View {
        let currentYear = Int(current.prefix(4)) ?? year
        VStack(spacing: 12) {
            HStack {
                Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous year")
                Spacer()
                Text(String(year)).font(.headline).monospacedDigit()
                Spacer()
                Button { year += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(year >= currentYear)
                    .accessibilityLabel("Next year")
            }
            .buttonStyle(.borderless)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { col in
                            cell(row * 4 + col + 1)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 236)
    }

    private func cell(_ month: Int) -> some View {
        let key = String(format: "%04d-%02d-01", year, month)
        let isShown = key == shown
        let isCurrent = key == current
        return Button { onPick(key) } label: {
            Text(Self.names[month - 1])
                .fontWeight(isShown ? .semibold : .regular)
                .foregroundStyle(isShown ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(isShown ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear),
                            in: .capsule)
                .overlay {
                    if isCurrent && !isShown { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(key > current)
        .opacity(key > current ? 0.35 : 1)
        .accessibilityIdentifier("month-\(key.prefix(7))")
    }
}

private struct DayCell: View {
    static let height: CGFloat = 58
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
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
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
        guard let entry else { return isFuture ? key : "\(key): no trading" }
        return "\(key): \(Fmt.signed(entry.pnl)) \(Fmt.percent(entry.percent))"
    }

    private var background: AnyShapeStyle {
        guard let entry, let tint = Fmt.tint(entry.pnl), maxAbs > 0 else {
            if isWeekend && entry == nil { return AnyShapeStyle(.clear) }
            // Future weekdays get a faint placeholder so the month's shape stays readable.
            return isFuture ? AnyShapeStyle(.quinary.opacity(0.45)) : AnyShapeStyle(.quinary)
        }
        return AnyShapeStyle(tint.opacity(0.08 + 0.30 * min(1, abs(entry.pnl) / maxAbs)))
    }
}

/// The month's total plus up/down day counts and the best and worst day.
private struct MonthStats: View {
    let summary: DailyPnL.Summary

    var body: some View {
        let days = summary.days.filter { abs($0.value.pnl) > 1e-9 }
        let up = days.values.filter { $0.pnl > 0 }.count
        let best = days.max { $0.value.pnl < $1.value.pnl }
        let worst = days.min { $0.value.pnl < $1.value.pnl }
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Month P&L").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.signed(summary.days.isEmpty ? nil : summary.month.pnl))
                        .font(.title2.weight(.semibold))
                    Text(Fmt.percent(summary.days.isEmpty ? nil : summary.month.percent))
                        .font(.callout)
                }
                .foregroundStyle(Fmt.color(summary.month.pnl))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("monthPnL")
            if !days.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Text("Up / down days").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(up)").foregroundStyle(Fmt.color(1))
                        Text("/").foregroundStyle(.tertiary)
                        Text("\(days.count - up)").foregroundStyle(Fmt.color(-1))
                    }
                    if let best, best.value.pnl > 0 { statRow("Best day", best) }
                    if let worst, worst.value.pnl < 0 { statRow("Worst day", worst) }
                }
                .font(.callout)
            }
        }
        .monospacedDigit()
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 10))
    }

    private func statRow(_ title: String, _ day: (key: String, value: DailyPnL.Entry)) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(Fmt.shortDay(day.key)).foregroundStyle(.tertiary)
            Text(Fmt.signed(day.value.pnl)).foregroundStyle(Fmt.color(day.value.pnl))
        }
    }

}

/// Per-holding earn/loss for one day, next to the portfolio calendar.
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
            HStack(alignment: .center) {
                Text(Fmt.dayTitle(day)).font(.headline)
                Spacer(minLength: 8)
                Amounts(entry: total, bold: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dayTotal")
            if !rows.isEmpty { Divider() }
            ForEach(sorted) { r in
                Button { onSelect(r.id) } label: {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.name).lineLimit(1)
                            Text(r.code).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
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

}

private struct Amounts: View {
    let entry: DailyPnL.Entry?
    let bold: Bool
    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(Fmt.signed(entry?.pnl)).fontWeight(bold ? .semibold : .regular)
            Text(Fmt.percent(entry?.percent)).font(.caption)
        }
        .foregroundStyle(Fmt.color(entry?.pnl))
        .monospacedDigit()
        .lineLimit(1)
    }
}
