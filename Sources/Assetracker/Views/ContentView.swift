import SwiftUI
import AppKit
import AssetrackerCore

struct HoldingRef: Identifiable { let id: Holding.ID }

struct LotEdit: Identifiable {
    let holdingID: Holding.ID
    let lot: Lot
    var id: Lot.ID { lot.id }
}

struct DCAEdit: Identifiable {
    let holdingID: Holding.ID
    let plan: DCAPlan
    var id: DCAPlan.ID { plan.id }
}

enum MainMode: String, CaseIterable, Identifiable {
    case holdings, calendar
    var id: String { rawValue }
    var title: String { self == .holdings ? "Holdings" : "Calendar" }
}

/// The calendar's zoom level: days of a month, months of a year, or every year since the first purchase.
enum CalendarZoom: String, CaseIterable, Identifiable {
    case month, year, all
    var id: String { rawValue }
    var title: String {
        switch self {
        case .month: "Month"
        case .year: "Year"
        case .all: "All"
        }
    }
    /// How the shown period is split into cells.
    var granularity: DailyPnL.Granularity {
        switch self {
        case .month: .day
        case .year: .month
        case .all: .year
        }
    }
    /// One cell's period: "day", "month" or "year".
    var cellUnit: String {
        switch self {
        case .month: "day"
        case .year: "month"
        case .all: "year"
        }
    }
}

final class UIState: ObservableObject {
    @Published var mode: MainMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
    }
    @Published var selection: Holding.ID? {
        didSet {
            if selection != nil, selection != oldValue {
                showInspector = true
            }
        }
    }
    /// Holding shown in the calendar; nil = whole portfolio (the default).
    @Published var calendarScope: Holding.ID?
    @Published var calendarZoom: CalendarZoom {
        didSet { UserDefaults.standard.set(calendarZoom.rawValue, forKey: Self.zoomKey) }
    }
    /// Persisted so a selected row and its details panel agree across launches.
    @Published var showInspector: Bool {
        didSet { UserDefaults.standard.set(showInspector, forKey: Self.inspectorKey) }
    }
    @Published var showAddHolding = false
    /// Details panel width when a divider drag began.
    var dragStartWidth: Double?
    @Published var addLotFor: HoldingRef?
    @Published var editingLot: LotEdit?
    @Published var addPlanFor: HoldingRef?
    @Published var editingPlan: DCAEdit?
    @Published var pendingDelete: Holding.ID?
    @Published var dismissedError: String?
    /// The last complete day's P&L, loaded while today's is still missing fund NAVs.
    @Published var previousDay: PreviousDay?
    @Published var sortOrder = [KeyPathComparator(\HoldingRow.valueKey, order: .reverse)]
    /// Only column visibility is persisted. Saved widths went stale when the window or details panel changed
    /// size, leaving columns too narrow or pushed off-screen, so widths are recomputed on every launch.
    @Published var columns: TableColumnCustomization<HoldingRow> {
        didSet {
            let visibility = HoldingListView.columnIDs.reduce(into: [String: Bool]()) { d, id in
                switch columns[visibility: id] {
                case .visible: d[id] = true
                case .hidden: d[id] = false
                default: break
                }
            }
            UserDefaults.standard.set(visibility, forKey: Self.columnsKey)
        }
    }

    private static let columnsKey = "holdingsTableColumnVisibility"
    private static let modeKey = "mainMode"
    private static let zoomKey = "calendarZoom"
    private static let inspectorKey = "showInspector"

    init() {
        showInspector = UserDefaults.standard.object(forKey: Self.inspectorKey) as? Bool ?? true
        mode = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(MainMode.init(rawValue:)) ?? .holdings
        calendarZoom = UserDefaults.standard.string(forKey: Self.zoomKey).flatMap(CalendarZoom.init(rawValue:)) ?? .month
        var columns = TableColumnCustomization<HoldingRow>()
        let saved = UserDefaults.standard.dictionary(forKey: Self.columnsKey) as? [String: Bool] ?? [:]
        for (id, visible) in saved { columns[visibility: id] = visible ? .visible : .hidden }
        self.columns = columns
        UserDefaults.standard.removeObject(forKey: "holdingsTableColumns")  // old format, stored widths
    }
}

private struct AutoRefreshKey: Equatable {
    let interval: RefreshInterval
    let tradingHoursOnly: Bool
}

struct ContentView: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(QuoteBook.self) private var quotes
    @Environment(HistoryBook.self) private var history
    @StateObject private var ui = UIState()
    /// Details panel's share of the holdings area width.
    @AppStorage("detailsFraction") private var detailsFraction = 0.45
    @AppStorage(SettingsKey.autoRefreshMinutes) private var autoRefresh = RefreshInterval.default
    @AppStorage(SettingsKey.refreshTradingHoursOnly) private var tradingHoursOnly = true
    /// Read only so the content re-renders when the gain/loss colors change (`Fmt.tint` reads the default).
    @AppStorage(SettingsKey.upColor) private var upColor = UpColor.default
    @AppStorage(SettingsKey.hideAmounts) private var hideAmounts = false

    /// Keeps the list at least 360pt and the details panel at least 460pt (the list gives way first).
    private func clampedDetailsWidth(_ width: Double, total: Double) -> Double {
        max(min(width, total - 360), min(460, total))
    }

    private func holding(_ id: Holding.ID?) -> Holding? {
        id.flatMap { id in store.holdings.first { $0.id == id } }
    }

    private func displayName(_ h: Holding) -> String { h.name.isEmpty ? h.code : h.name }

    /// The actions offered for a holding, shared by the table's context menu and the details panel.
    private var actions: HoldingActions {
        HoldingActions(
            addLot: { ui.addLotFor = HoldingRef(id: $0) },
            addPlan: { ui.addPlanFor = HoldingRef(id: $0) },
            showCalendar: { id in
                ui.calendarScope = id
                ui.mode = .calendar
            },
            copyCode: { id in holding(id).map { copyToPasteboard($0.code) } },
            copyName: { id in
                guard let h = holding(id) else { return }
                copyToPasteboard(h.name.isEmpty ? (quotes.quotes[h.symbol]?.name ?? h.code) : h.name)
            },
            delete: { ui.pendingDelete = $0 })
    }

    var body: some View {
        let all = HoldingRow.all(store, quotes)
        main(all)
            .id(upColor)
            .navigationTitle("Assetracker")
            .navigationSubtitle(subtitle)
            .toolbar { toolbar }
            .environmentObject(ui)
            .focusedSceneObject(ui)
            .sheet(isPresented: $ui.showAddHolding) {
                AddHoldingSheet { code, market, lot in
                    ui.selection = store.addHolding(code: code, market: market, lot: lot)
                }
            }
            .sheet(item: $ui.addLotFor) { ref in
                LotSheet(title: "New Purchase — \(holding(ref.id).map(displayName) ?? "")",
                         isFund: holding(ref.id)?.market == .fund) { lot in
                    store.addLot(lot, to: ref.id)
                }
            }
            .sheet(item: $ui.editingLot) { edit in
                LotSheet(title: "Edit Purchase — \(holding(edit.holdingID).map(displayName) ?? "")",
                         isFund: holding(edit.holdingID)?.market == .fund, initial: edit.lot) { lot in
                    store.updateLot(lot, in: edit.holdingID)
                }
            }
            .sheet(item: $ui.addPlanFor) { ref in
                DCASheet(title: "New DCA Plan — \(holding(ref.id).map(displayName) ?? "")",
                          isFund: holding(ref.id)?.market == .fund) { plan in
                    store.addPlan(plan, to: ref.id)
                }
            }
            .sheet(item: $ui.editingPlan) { edit in
                DCASheet(title: "Edit DCA Plan — \(holding(edit.holdingID).map(displayName) ?? "")",
                          isFund: holding(edit.holdingID)?.market == .fund, initial: edit.plan) { plan in
                    store.updatePlan(plan, in: edit.holdingID)
                }
            }
            .confirmationDialog(
                "Delete \(holding(ui.pendingDelete).map(displayName) ?? "holding") and all its purchases?",
                isPresented: Binding(get: { ui.pendingDelete != nil }, set: { if !$0 { ui.pendingDelete = nil } }),
                presenting: ui.pendingDelete
            ) { id in
                Button("Delete", role: .destructive) {
                    store.removeHolding(id)
                    if ui.selection == id { ui.selection = nil }
                }
            } message: { _ in
                Text("This can't be undone.")
            }
            // Refresh on launch and whenever the set of symbols changes (e.g. a holding was added).
            .task(id: Set(store.holdings.map(\.symbol))) { await quotes.refresh(store) }
            // Auto refresh at the interval chosen in Settings. The quote throttle follows the interval so each
            // tick actually fetches; QuoteBook.refresh still skips fresh symbols and overlapping loads.
            .task(id: AutoRefreshKey(interval: autoRefresh, tradingHoursOnly: tradingHoursOnly)) {
                quotes.minInterval = autoRefresh.quoteThrottle
                guard let seconds = autoRefresh.seconds else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(seconds))
                    guard !Task.isCancelled else { return }
                    if !tradingHoursOnly || MarketHours.isTrading(.now) { await quotes.refresh(store) }
                }
            }
            // Fill in due DCA purchases on launch, whenever a plan is added or edited, and hourly
            // after that so a long-running app picks up new closes.
            .task(id: planKey) {
                while !Task.isCancelled {
                    await DCARunner.run(store: store, history: history)
                    try? await Task.sleep(for: .seconds(3600))
                }
            }
            .alert("Error", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
                Button("OK") { store.lastError = nil }
            } message: {
                Text(store.lastError ?? "")
            }
    }

    /// Changes when plans are added, removed or edited, but not when a run only moves their progress.
    private var planKey: [DCAPlan] {
        store.holdings.flatMap(\.plans).map { var p = $0; p.processedThrough = ""; return p }
    }

    private func refresh() async {
        await quotes.refresh(store)
        await DCARunner.run(store: store, history: history)
    }

    /// Portfolio P&L for `day` from daily bars, the same math as that day's calendar cell.
    private func loadPreviousDay(_ day: String?) async {
        guard let day else { ui.previousDay = nil; return }
        let from = DayKey.adding(-HistoryBook.lookbackDays, to: day)
        var bars: [String: [DailyBar]] = [:]
        for symbol in Set(store.holdings.map(\.symbol)) {
            bars[symbol] = await history.history(symbol, from: from)
        }
        guard !Task.isCancelled else { return }
        let summary = DailyPnL.combine(DailyPnL.byHolding(holdings: store.holdings, bars: bars, quotes: quotes.quotes,
                                                          from: day, to: day).values)
        ui.previousDay = summary.days[day].map { PreviousDay(day: day, entry: $0) }
    }

    private var subtitle: String {
        if quotes.isLoading { return "Refreshing…" }
        if let d = quotes.updatedAt(store) { return "Updated \(d.formatted(date: .omitted, time: .shortened))" }
        return ""
    }

    private var refreshHelp: String {
        if let next = quotes.nextRefreshAllowed(store) {
            let minutes = Int(quotes.minInterval / 60)
            let every = minutes == 1 ? "minute" : "\(minutes) minutes"
            return "Prices are refreshed at most every \(every); next after \(next.formatted(date: .omitted, time: .shortened)) (⌘R)"
        }
        return "Refresh prices (⌘R)"
    }

    @ViewBuilder private func main(_ all: [HoldingRow]) -> some View {
        if all.isEmpty {
            ContentUnavailableView {
                Label("No Holdings Yet", systemImage: "chart.line.uptrend.xyaxis")
            } description: {
                Text("Add a stock, ETF, or fund to start tracking P&L.")
            } actions: {
                Button("Add Holding…") { ui.showAddHolding = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            let rows = all.sorted(using: ui.sortOrder)
            let total = PnL.total(all.map(\.pnl))
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    let stale = StaleNAVs.find(all)
                    PortfolioHeader(total: total, sessionDay: sessionDay(all), staleNAVs: stale,
                                    previousDay: ui.previousDay)
                        .task(id: "\(stale?.previous ?? "")|\(store.holdings.map(\.lots))|\(String(describing: quotes.lastUpdated))") {
                            await loadPreviousDay(stale?.previous)
                        }
                    if let err = quotes.lastError, err != ui.dismissedError {
                        ErrorBanner(message: err) { ui.dismissedError = err }
                    }
                }
                .padding([.horizontal, .top], 16)
                .padding(.bottom, 10)
                switch ui.mode {
                case .holdings:
                    // Details panel lives inside the Holdings content (not a window inspector), so the
                    // toolbar never re-lays out when switching tabs. HSplitView ignores ideal widths, so the split is
                    // a plain HStack sized by a remembered fraction (default a bit under half) with a draggable divider.
                    GeometryReader { geo in
                        let w = geo.size.width
                        let detailsWidth = clampedDetailsWidth(w * detailsFraction, total: w)
                        HStack(spacing: 0) {
                            HoldingListView(rows: rows, totalValue: total.marketValue, actions: actions)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            if ui.showInspector {
                                SplitDivider(
                                    onChanged: { dx in
                                        let start = ui.dragStartWidth ?? detailsWidth
                                        ui.dragStartWidth = start
                                        detailsFraction = clampedDetailsWidth(start - dx, total: w) / w
                                    },
                                    onEnded: { ui.dragStartWidth = nil })
                                inspector(all)
                                    .frame(width: detailsWidth)
                                    .frame(maxHeight: .infinity)
                            }
                        }
                    }
                case .calendar:
                    MonthPnLView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 380)
        }
    }

    @ViewBuilder private func inspector(_ all: [HoldingRow]) -> some View {
        if let id = ui.selection, let row = all.first(where: { $0.id == id }) {
            HoldingDetailView(row: row,
                              totalValue: PnL.total(all.map(\.pnl)).marketValue,
                              actions: actions,
                              onEditLot: { ui.editingLot = LotEdit(holdingID: id, lot: $0) },
                              onEditPlan: { ui.editingPlan = DCAEdit(holdingID: id, plan: $0) })
        } else {
            ContentUnavailableView("No Selection", systemImage: "sidebar.trailing",
                                   description: Text("Select a holding to see its position and purchases."))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("View", selection: $ui.mode) {
                ForEach(MainMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("Switch between holdings (⌘1) and the daily P&L calendar (⌘2)")
            .accessibilityIdentifier("modePicker")
        }
        ToolbarItem {
            Button { Task { await refresh() } } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: quotes.isLoading)
            }
            .disabled(quotes.isLoading || store.holdings.isEmpty)
            .help(refreshHelp)
            .accessibilityIdentifier("refresh")
        }
        // No spacer before or after, so it shares the refresh / add capsule.
        ToolbarItem {
            Button { hideAmounts.toggle() } label: {
                Label(hideAmounts ? "Show Amounts" : "Hide Amounts",
                      systemImage: hideAmounts ? "eye.slash" : "eye")
            }
            .help(hideAmounts ? "Show amounts (⇧⌘H)" : "Hide amounts and quantities (⇧⌘H)")
            .accessibilityIdentifier("hideAmounts")
        }
        ToolbarItem {
            // ⌘N lives on File ▸ New Holding… (AppCommands).
            Button { ui.showAddHolding = true } label: { Label("Add Holding", systemImage: "plus") }
                .help("Add a stock or fund (⌘N)")
                .accessibilityIdentifier("addHolding")
        }
        // Kept in the toolbar (disabled) in Calendar mode so the toolbar layout never changes.
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button { ui.showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.trailing") }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Show or hide the details panel (⌥⌘I)")
                .disabled(ui.mode != .holdings)
        }
    }
}

/// Thin vertical divider between the holdings list and details panel; drag to resize.
private struct SplitDivider: View {
    let onChanged: (Double) -> Void
    let onEnded: () -> Void
    var body: some View {
        // A 7pt grab strip with a 1pt line in the middle.
        Color.clear
            .frame(width: 7)
            .frame(maxHeight: .infinity)
            .overlay { Divider() }
            .contentShape(.rect)
            .onHover { inside in
                if inside { NSCursor.columnResize.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { onChanged($0.translation.width) }
                .onEnded { _ in onEnded() })
    }
}

/// What can be done to a holding; one set of closures feeds every menu that offers these actions.
struct HoldingActions {
    let addLot: (Holding.ID) -> Void
    let addPlan: (Holding.ID) -> Void
    let showCalendar: (Holding.ID) -> Void
    let copyCode: (Holding.ID) -> Void
    let copyName: (Holding.ID) -> Void
    let delete: (Holding.ID) -> Void
}

/// The holding menu, identical in the holdings table's context menu and the details panel's ⋯ menu.
struct HoldingMenuItems: View {
    let id: Holding.ID
    let actions: HoldingActions
    var body: some View {
        Button("New Purchase…", systemImage: "plus") { actions.addLot(id) }
        Button("New DCA Plan…", systemImage: "repeat") { actions.addPlan(id) }
        Divider()
        Button("Show in Calendar", systemImage: "calendar") { actions.showCalendar(id) }
        Button("Copy Code", systemImage: "number") { actions.copyCode(id) }
        Button("Copy Name", systemImage: "doc.on.doc") { actions.copyName(id) }
        Divider()
        Button("Delete Holding…", systemImage: "trash", role: .destructive) { actions.delete(id) }
    }
}

struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).lineLimit(2)
            Spacer()
            Button(action: onDismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Dismiss")
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
    }
}
