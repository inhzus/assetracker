import SwiftUI
import AppKit
import AssetrackerCore

/// P&L calendar for the portfolio or one holding: days of a month, months of a year, or one cell per year.
struct MonthPnLView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(QuoteBook.self) private var quotes
    @Environment(HistoryBook.self) private var history
    @EnvironmentObject private var ui: UIState
    @StateObject private var local = LocalState()

    private final class LocalState: ObservableObject {
        @Published var dismissedError: String?
        /// Selected cell, as its period's first day key.
        @Published var selected: String?
        /// First day of the month shown (the year view shows this month's year); nil = the current month.
        @Published var anchor: String?
        @Published var showPicker = false
    }

    private var zoom: CalendarZoom { ui.calendarZoom }

    /// First day of the anchor month; reads state directly so keyboard shortcuts never act on a stale period.
    private var anchorMonth: String {
        let current = DayKey.monthStart(DayKey.key(.now))
        return local.anchor.flatMap { $0 < current ? $0 : nil } ?? current
    }

    /// Holdings the calendar covers: the scoped one, or all of them.
    private var scopedHoldings: [Holding] {
        if let id = ui.calendarScope, let h = store.holdings.first(where: { $0.id == id }) { return [h] }
        return store.holdings
    }

    /// First day of the first purchase year in scope (the current year when nothing is bought yet).
    private var firstYearStart: String {
        let today = DayKey.key(.now)
        let first = scopedHoldings.flatMap(\.lots).map(\.day).min() ?? today
        return DayKey.yearStart(min(first, today))
    }

    /// Inclusive day range shown at the current zoom.
    private var period: (start: String, end: String) {
        switch zoom {
        case .month: (anchorMonth, DayKey.monthEnd(anchorMonth))
        case .year: (DayKey.yearStart(anchorMonth), DayKey.yearEnd(anchorMonth))
        case .all: (firstYearStart, DayKey.yearEnd(DayKey.key(.now)))
        }
    }

    private var isCurrent: Bool {
        let today = DayKey.key(.now)
        switch zoom {
        case .month: return anchorMonth == DayKey.monthStart(today)
        case .year: return DayKey.yearStart(anchorMonth) == DayKey.yearStart(today)
        case .all: return true
        }
    }

    /// Unit the arrows step by.
    private var stepUnit: String { zoom == .month ? "month" : "year" }

    private func show(_ month: String) {
        let current = DayKey.monthStart(DayKey.key(.now))
        let key = min(DayKey.monthStart(month), current)
        local.anchor = key == current ? nil : key
        local.selected = nil
    }

    private func shift(_ steps: Int) {
        guard zoom != .all, !(steps > 0 && isCurrent),
              let d = DayKey.date(anchorMonth),
              let m = DayKey.calendar.date(byAdding: .month, value: zoom == .month ? steps : 12 * steps, to: d)
        else { return }
        show(DayKey.key(m))
    }

    /// Opens a year cell as a year, or a month cell as a month.
    private func open(_ key: String) {
        switch zoom {
        case .month: return
        case .year: ui.calendarZoom = .month
        case .all: ui.calendarZoom = .year
        }
        show(key)
    }

    private func name(_ h: Holding) -> String {
        h.name.isEmpty ? (quotes.quotes[h.symbol]?.name ?? h.code) : h.name
    }

    var body: some View {
        let today = DayKey.key(.now)
        let (start, end) = period
        let g = zoom.granularity
        let byHolding = DailyPnL.byHolding(holdings: store.holdings, bars: history.bars, quotes: quotes.quotes,
                                           from: start, to: min(today, end), by: g)
        let scoped = ui.calendarScope.flatMap { id in store.holdings.first { $0.id == id } }
        let summary = scoped.map { byHolding[$0.id] ?? DailyPnL.Summary() } ?? DailyPnL.combine(byHolding.values)
        let cells = summary.days
        let maxAbs = cells.values.map { abs($0.pnl) }.max() ?? 0
        let todayKey = g.key(today)
        let selected = local.selected.flatMap { $0 <= today && $0 >= start && $0 <= end && g.key($0) == $0 ? $0 : nil }
            ?? (cells[todayKey] != nil ? todayKey : cells.keys.max())
        let symbols = Array(Set(store.holdings.map(\.symbol))).sorted()

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Zoom and scope controls share the title row when there's room, otherwise drop below it.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        titleRow(start: start)
                        Spacer(minLength: 8)
                        zoomPicker
                        scopePicker
                        nav
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            titleRow(start: start)
                            Spacer(minLength: 8)
                            nav
                        }
                        HStack(spacing: 10) {
                            zoomPicker
                            scopePicker
                        }
                    }
                }
                .background { shortcuts }
                if let err = history.lastError, err != local.dismissedError {
                    ErrorBanner(message: err) { local.dismissedError = err }
                }
                // Calendar and side panel next to each other when there's room, stacked otherwise.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        calendar(start: start, end: end, today: today, cells: cells, maxAbs: maxAbs,
                                 selected: selected)
                            .frame(minWidth: 480)
                        side(summary: summary, scoped: scoped, byHolding: byHolding, selected: selected)
                            .frame(width: 300)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        calendar(start: start, end: end, today: today, cells: cells, maxAbs: maxAbs,
                                 selected: selected)
                        side(summary: summary, scoped: scoped, byHolding: byHolding, selected: selected)
                    }
                }
            }
            .padding(16)
        }
        .task(id: "\(start)|\(symbols)") { await history.ensure(symbols, from: start) }
    }

    @ViewBuilder
    private func calendar(start: String, end: String, today: String, cells: [String: DailyPnL.Entry],
                          maxAbs: Double, selected: String?) -> some View {
        switch zoom {
        case .month:
            grid(start: start, end: end, today: today, daily: cells, maxAbs: maxAbs, selected: selected)
        case .year:
            let year = String(start.prefix(4))
            periodGrid(keys: (1...12).map { String(format: "%@-%02d-01", year, $0) }, label: Fmt.monthName,
                       today: today, cells: cells, maxAbs: maxAbs, selected: selected)
        case .all:
            let first = Int(start.prefix(4)) ?? 2000
            let last = Int(today.prefix(4)) ?? first
            periodGrid(keys: (first...max(first, last)).map { String(format: "%04d-01-01", $0) }, label: Fmt.year,
                       today: today, cells: cells, maxAbs: maxAbs, selected: selected)
        }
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
            ForEach(DayKey.weeks(start, end), id: \.self) { week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { col, key in
                        if let key {
                            DayCell(key: key, entry: daily[key], isToday: key == today,
                                    isSelected: key == selected, isFuture: key > today,
                                    isWeekend: col >= 5, maxAbs: maxAbs)
                                .frame(maxWidth: col >= 5 ? Self.weekendWidth : .infinity)
                                .onTapGesture { if key <= today { local.selected = key } }
                                .contextMenu { if key <= today { cellMenu(key, entry: daily[key]) } }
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

    /// Month or year cells, four to a row. Click selects; double-click opens the period.
    private func periodGrid(keys: [String], label: @escaping (String) -> String, today: String,
                            cells: [String: DailyPnL.Entry], maxAbs: Double, selected: String?) -> some View {
        let g = zoom.granularity
        let rows = stride(from: 0, to: keys.count, by: 4).map { Array(keys[$0..<min($0 + 4, keys.count)]) }
        // A year's three rows of months get taller cells so the grid isn't a short strip above empty space.
        let cellHeight: CGFloat = rows.count <= 3 ? 136 : PeriodCell.height
        return Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(0..<4, id: \.self) { col in
                        if col < row.count {
                            let key = row[col]
                            PeriodCell(key: key, title: label(key), unit: zoom.cellUnit, height: cellHeight, entry: cells[key],
                                       isCurrent: key == g.key(today), isSelected: key == selected,
                                       isFuture: key > today, maxAbs: maxAbs)
                                .onTapGesture(count: 2) { if key <= today { open(key) } }
                                .onTapGesture { if key <= today { local.selected = key } }
                                .contextMenu { if key <= today { cellMenu(key, entry: cells[key]) } }
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: cellHeight)
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Right-click menu for a calendar cell that has happened.
    @ViewBuilder private func cellMenu(_ key: String, entry: DailyPnL.Entry?) -> some View {
        let g = zoom.granularity
        Button("Show Breakdown", systemImage: "list.bullet") { local.selected = key }
        switch zoom {
        case .month: EmptyView()
        case .year: Button("Open \(Fmt.monthTitle(key))", systemImage: "calendar") { open(key) }
        case .all: Button("Open \(Fmt.year(key))", systemImage: "calendar") { open(key) }
        }
        if let entry {
            Divider()
            Button("Copy P&L", systemImage: "doc.on.doc") {
                copyToPasteboard("\(Fmt.bucketTitle(key, g)): \(Fmt.signed(entry.pnl)) (\(Fmt.percent(entry.percent)))")
            }
        }
        if ui.calendarScope != nil {
            Divider()
            Button("Show Whole Portfolio", systemImage: "chart.pie") { ui.calendarScope = nil }
        }
    }

    /// A fund with no figure for `day` yet because that day's NAV isn't published.
    private func navPending(_ h: Holding, day: String, entry: DailyPnL.Entry?) -> Bool {
        guard zoom == .month, entry == nil, h.market == .fund, day <= DayKey.key(.now),
              h.lots.contains(where: { $0.day <= day }) else { return false }
        return day > (history.bars[h.symbol]?.last?.date ?? "")
    }

    private func titleRow(start: String) -> some View {
        // A hidden widest-case label pins the row's width, so switching views or loading never changes which
        // header layout fits (and the zoom switch stays put).
        ZStack(alignment: .leading) {
            HStack(spacing: 8) {
                titleLabel(Fmt.monthTitle(String(start.prefix(4)) + "-09-01"), chevron: true)
                ProgressView().controlSize(.small)
            }
            .hidden()
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                title(start: start)
                ProgressView().controlSize(.small).opacity(history.isLoading ? 1 : 0)
            }
        }
    }

    @ViewBuilder
    private func title(start: String) -> some View {
        let current = DayKey.monthStart(DayKey.key(.now))
        switch zoom {
        case .month:
            pickerButton(Fmt.monthTitle(start), help: "Choose a month") {
                MonthPicker(shown: start, current: current, latest: current) { key in
                    show(key)
                    local.showPicker = false
                }
            }
        case .year:
            pickerButton(Fmt.year(start), help: "Choose a year") {
                YearPicker(shown: start, first: min(firstYearStart, start), current: DayKey.yearStart(current)) { key in
                    show(key)
                    local.showPicker = false
                }
            }
        case .all:
            titleLabel("All Years", chevron: false)
                .accessibilityIdentifier("periodTitle")
        }
    }

    /// The period title text, with the picker chevron when it opens one.
    private func titleLabel(_ title: String, chevron: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.title2.weight(.semibold))
            if chevron {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(local.showPicker ? 180 : 0))
            }
        }
        .fixedSize()
    }

    /// The period title, opening `picker` in a popover.
    private func pickerButton<P: View>(_ title: String, help: String, @ViewBuilder picker: @escaping () -> P) -> some View {
        Button { local.showPicker.toggle() } label: {
            titleLabel(title, chevron: true).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityIdentifier("periodTitle")
        .popover(isPresented: $local.showPicker, attachmentAnchor: .point(.bottomTrailing), arrowEdge: .bottom,
                 content: picker)
    }

    /// Previous / Today / Next in one glass capsule. Invisible and inert in the all-years view, but it keeps its
    /// space so the controls beside it don't move when switching views.
    private var nav: some View {
        HStack(spacing: 0) {
            Button { shift(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 22, height: 18)
            }
            .help("Previous \(stepUnit) (⌘←)")
            .accessibilityLabel("Previous \(stepUnit)")
            .accessibilityIdentifier("prevPeriod")
            Divider().frame(height: 14)
            Button("Today") { local.anchor = nil; local.selected = nil }
                .padding(.horizontal, 4)
                .disabled(isCurrent && local.selected == nil)
                .help("Jump to the current \(stepUnit)")
                .accessibilityIdentifier("today")
            Divider().frame(height: 14)
            Button { shift(1) } label: {
                Image(systemName: "chevron.right").frame(width: 22, height: 18)
            }
            .disabled(isCurrent)
            .help("Next \(stepUnit) (⌘→)")
            .accessibilityLabel("Next \(stepUnit)")
            .accessibilityIdentifier("nextPeriod")
        }
        .buttonStyle(.borderless)
        .fontWeight(.medium)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassEffect(.regular.interactive(), in: .capsule)
        .fixedSize()
        .opacity(zoom == .all ? 0 : 1)
        .disabled(zoom == .all)
        .accessibilityHidden(zoom == .all)
    }

    /// ⌘← / ⌘→ live on hidden buttons so they're registered once, whichever header layout is shown.
    private var shortcuts: some View {
        HStack(spacing: 0) {
            Button("Previous") { shift(-1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Next") { shift(1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private var zoomPicker: some View {
        Picker("View", selection: $ui.calendarZoom) {
            ForEach(CalendarZoom.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Show days of a month, months of a year, or every year")
        .accessibilityIdentifier("calendarZoom")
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
        let g = zoom.granularity
        VStack(alignment: .leading, spacing: 12) {
            PeriodStats(summary: summary, zoom: zoom)
            if let selected {
                let onOpen: (() -> Void)? = zoom == .month ? nil : { open(selected) }
                let openHelp = zoom == .year ? "Show this month's days" : "Show this year's months"
                if scoped == nil {
                    DayBreakdown(title: Fmt.bucketTitle(selected, g), total: summary.days[selected],
                                 rows: store.holdings.map { h in
                                     let entry = byHolding[h.id]?.days[selected]
                                     return DayBreakdown.Row(id: h.id, name: name(h), code: h.code, entry: entry,
                                                             navPending: navPending(h, day: selected, entry: entry))
                                 },
                                 onSelect: { ui.calendarScope = $0 },
                                 onShowInHoldings: { id in
                                     ui.selection = id
                                     ui.mode = .holdings
                                 },
                                 onOpen: onOpen, openHelp: openHelp)
                } else {
                    DayBreakdown(title: Fmt.bucketTitle(selected, g), total: summary.days[selected], rows: [],
                                 onSelect: { _ in }, onShowInHoldings: { _ in }, onOpen: onOpen, openHelp: openHelp)
                }
            }
        }
    }

    /// Markets are closed on weekends, so those columns get just enough room for the date (or an odd entry).
    private static let weekendWidth: CGFloat = 64
}

/// A 4-column grid of years from `first` through `current`; the shown year is filled, the current one ringed.
struct YearPicker: View {
    let shown: String
    let first: String
    let current: String
    let onPick: (String) -> Void

    var body: some View {
        let from = Int(first.prefix(4)) ?? 2000
        let to = max(from, Int(current.prefix(4)) ?? from)
        let years = Array(from...to)
        let rows = stride(from: 0, to: years.count, by: 4).map { Array(years[$0..<min($0 + 4, years.count)]) }
        ScrollView {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(rows, id: \.self) { row in
                    GridRow {
                        ForEach(0..<4, id: \.self) { col in
                            if col < row.count { cell(row[col]) } else { Color.clear.frame(height: 28) }
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 236)
        .frame(maxHeight: 240)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cell(_ year: Int) -> some View {
        let key = String(format: "%04d-01-01", year)
        let isShown = key == DayKey.yearStart(shown)
        let isCurrent = key == current
        return Button { onPick(key) } label: {
            Text(String(year))
                .monospacedDigit()
                .fontWeight(isShown ? .semibold : .regular)
                .foregroundStyle(isShown ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(isShown ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .capsule)
                .overlay {
                    if isCurrent && !isShown { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pickYear-\(year)")
    }
}

/// Year stepper over a 4×3 grid of months; the current month is ringed, months after `latest` are disabled.
struct MonthPicker: View {
    let shown: String
    let current: String
    /// First day of the last pickable month; nil = no limit.
    var latest: String?
    let onPick: (String) -> Void
    @StateObject private var model: Model

    private final class Model: ObservableObject {
        @Published var year: Int
        init(year: Int) { self.year = year }
    }

    init(shown: String, current: String, latest: String? = nil, onPick: @escaping (String) -> Void) {
        self.shown = shown
        self.current = current
        self.latest = latest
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
        let lastYear = latest.flatMap { Int($0.prefix(4)) }
        VStack(spacing: 12) {
            HStack {
                Button { year -= 1 } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Previous year")
                Spacer()
                Text(String(year)).font(.headline).monospacedDigit()
                Spacer()
                Button { year += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(lastYear.map { year >= $0 } ?? false)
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
        .disabled(latest.map { key > $0 } ?? false)
        .opacity(latest.map { key > $0 } ?? false ? 0.35 : 1)
        .accessibilityIdentifier("month-\(key.prefix(7))")
    }
}

/// Heat tint shared by day and period cells: stronger red/green for bigger moves relative to `maxAbs`.
private func heat(_ entry: DailyPnL.Entry?, maxAbs: Double, isFuture: Bool, clearWhenEmpty: Bool) -> AnyShapeStyle {
    guard let entry, let tint = Fmt.tint(entry.pnl), maxAbs > 0 else {
        if clearWhenEmpty && entry == nil { return AnyShapeStyle(.clear) }
        // Future cells are unfilled (FutureOutline draws them) so it's clear where the past ends.
        return isFuture ? AnyShapeStyle(.clear) : AnyShapeStyle(.quinary)
    }
    return AnyShapeStyle(tint.opacity(0.08 + 0.30 * min(1, abs(entry.pnl) / maxAbs)))
}

/// Faint outline for a cell that hasn't happened yet, keeping the period's shape readable without a fill.
private struct FutureOutline: ViewModifier {
    let isFuture: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if isFuture { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary.opacity(0.6), lineWidth: 1) }
        }
    }
}

/// Ring for the current period (accent) and the selected one (gray, or a thicker accent ring when both).
private struct CellRing: ViewModifier {
    let isCurrent: Bool
    let isSelected: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if isCurrent {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 1.5)
            } else if isSelected {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary, lineWidth: 2)
            }
        }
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
                        .sensitive()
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
        .background(heat(entry, maxAbs: maxAbs, isFuture: isFuture, clearWhenEmpty: isWeekend),
                    in: .rect(cornerRadius: 8))
        .modifier(FutureOutline(isFuture: isFuture && !isWeekend))
        .modifier(CellRing(isCurrent: isToday, isSelected: isSelected))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("day-\(key)")
    }

    /// Keeps the amount out of the accessibility label while amounts are hidden.
    @AppStorage(SettingsKey.hideAmounts) private var hide = false

    private var label: String {
        guard let entry else { return isFuture ? key : "\(key): no trading" }
        return "\(key): \(hide ? "hidden" : Fmt.signed(entry.pnl)) \(Fmt.percent(entry.percent))"
    }
}

/// A month (in the year view) or a year (in the all-years view) with its P&L.
private struct PeriodCell: View {
    /// Default height; the year view passes a taller one for its three rows of months.
    static let height: CGFloat = 104
    let key: String
    let title: String
    /// "month" or "year"
    let unit: String
    var height: CGFloat = PeriodCell.height
    let entry: DailyPnL.Entry?
    let isCurrent: Bool
    let isSelected: Bool
    let isFuture: Bool
    let maxAbs: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.callout.weight(isCurrent ? .bold : .medium))
                .foregroundStyle(isFuture ? .tertiary : .secondary)
            Spacer(minLength: 0)
            if let entry {
                Group {
                    Text(Fmt.signed(entry.pnl, digits: abs(entry.pnl) >= 100_000 ? 0 : 2))
                        .font(.title2.weight(.semibold))
                        .sensitive()
                    Text(Fmt.percent(entry.percent))
                        .font(.callout)
                }
                .foregroundStyle(Fmt.color(entry.pnl))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
        .background(heat(entry, maxAbs: maxAbs, isFuture: isFuture, clearWhenEmpty: false), in: .rect(cornerRadius: 8))
        .modifier(FutureOutline(isFuture: isFuture))
        .modifier(CellRing(isCurrent: isCurrent, isSelected: isSelected))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("\(unit)-\(unit == "year" ? String(key.prefix(4)) : String(key.prefix(7)))")
    }

    /// Keeps the amount out of the accessibility label while amounts are hidden.
    @AppStorage(SettingsKey.hideAmounts) private var hide = false

    private var label: String {
        guard let entry else { return isFuture ? title : "\(title): no trading" }
        return "\(title): \(hide ? "hidden" : Fmt.signed(entry.pnl)) \(Fmt.percent(entry.percent))"
    }
}

/// The period's total plus up/down cell counts and the best and worst cell.
private struct PeriodStats: View {
    let summary: DailyPnL.Summary
    let zoom: CalendarZoom

    var body: some View {
        let cells = summary.days.filter { abs($0.value.pnl) > 1e-9 }
        let up = cells.values.filter { $0.pnl > 0 }.count
        let best = cells.max { $0.value.pnl < $1.value.pnl }
        let worst = cells.min { $0.value.pnl < $1.value.pnl }
        let unit = zoom.cellUnit
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Fmt.signed(summary.days.isEmpty ? nil : summary.month.pnl))
                        .font(.title2.weight(.semibold))
                        .sensitive()
                    Text(Fmt.percent(summary.days.isEmpty ? nil : summary.month.percent))
                        .font(.callout)
                }
                .foregroundStyle(Fmt.color(summary.month.pnl))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("periodPnL")
            if !cells.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Text("Up / down \(unit)s").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(up)").foregroundStyle(Fmt.color(1))
                        Text("/").foregroundStyle(.tertiary)
                        Text("\(cells.count - up)").foregroundStyle(Fmt.color(-1))
                    }
                    if let best, best.value.pnl > 0 { statRow("Best \(unit)", best) }
                    if let worst, worst.value.pnl < 0 { statRow("Worst \(unit)", worst) }
                }
                .font(.callout)
            }
        }
        .monospacedDigit()
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 10))
    }

    private var title: String {
        switch zoom {
        case .month: "Month P&L"
        case .year: "Year P&L"
        case .all: "Total P&L"
        }
    }

    private func statRow(_ title: String, _ cell: (key: String, value: DailyPnL.Entry)) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(Fmt.bucket(cell.key, zoom.granularity)).foregroundStyle(.tertiary)
            Text(Fmt.signed(cell.value.pnl)).foregroundStyle(Fmt.color(cell.value.pnl)).sensitive()
        }
    }
}

/// Per-holding earn/loss for the selected day, month or year, next to the portfolio calendar.
private struct DayBreakdown: View {
    struct Row: Identifiable {
        let id: Holding.ID
        let name: String
        let code: String
        let entry: DailyPnL.Entry?
        /// A fund whose NAV for this day isn't out yet.
        var navPending = false
    }

    let title: String
    let total: DailyPnL.Entry?
    let rows: [Row]
    let onSelect: (Holding.ID) -> Void
    let onShowInHoldings: (Holding.ID) -> Void
    /// Opens the selected month or year at the next zoom level; nil for days.
    var onOpen: (() -> Void)?
    var openHelp = ""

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
                if let onOpen {
                    Button(action: onOpen) {
                        HStack(spacing: 4) {
                            Text(title).font(.headline)
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(openHelp)
                    .accessibilityIdentifier("openPeriod")
                } else {
                    Text(title).font(.headline)
                }
                Spacer(minLength: 8)
                Amounts(entry: total, bold: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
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
                        if r.navPending {
                            Label("NAV pending", systemImage: "hourglass")
                                .font(.caption).foregroundStyle(.secondary)
                                .help("This fund publishes the day's NAV in the evening")
                        } else {
                            Amounts(entry: r.entry, bold: false)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Show \(r.name)'s calendar")
                .contextMenu {
                    Button("Show \(r.name)'s Calendar", systemImage: "calendar") { onSelect(r.id) }
                    Button("Show in Holdings", systemImage: "list.bullet.rectangle") { onShowInHoldings(r.id) }
                    Divider()
                    Button("Copy Code", systemImage: "number") { copyToPasteboard(r.code) }
                    Button("Copy Name", systemImage: "doc.on.doc") { copyToPasteboard(r.name) }
                }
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
            Text(Fmt.signed(entry?.pnl)).fontWeight(bold ? .semibold : .regular).sensitive()
            if entry != nil { Text(Fmt.percent(entry?.percent)).font(.caption) }
        }
        .foregroundStyle(Fmt.color(entry?.pnl))
        .monospacedDigit()
        .lineLimit(1)
    }
}

func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
