import SwiftUI
import AssetrackerCore

// Note: SwiftUI's `@State` is a macro whose plugin ships only with Xcode (not Command Line Tools),
// so view-local state uses `@StateObject` + `ObservableObject` instead.

@main
struct AssetrackerApp: App {
    private let store: PortfolioStore = {
        // ASSETRACKER_DATA overrides the data file (used for GUI testing).
        if let path = ProcessInfo.processInfo.environment["ASSETRACKER_DATA"] {
            return PortfolioStore(fileURL: URL(fileURLWithPath: path))
        }
        return PortfolioStore()
    }()
    private let cache = MarketCache()
    private let quotes: QuoteBook
    private let history: HistoryBook

    init() {
        quotes = QuoteBook(cache: cache)
        history = HistoryBook(cache: cache)
    }

    var body: some Scene {
        Window("Assetracker", id: "main") {
            ContentView()
                .environment(store)
                .environment(quotes)
                .environment(history)
                .frame(minWidth: 900, minHeight: 440)
                .environment(\.locale, Fmt.locale)
        }
        .defaultSize(width: 1440, height: 720)
        .commands {
            AppCommands()
            CommandGroup(after: .toolbar) {
                Button("Refresh Prices") {
                    Task {
                        await quotes.refresh(store)
                        await DCARunner.run(store: store, history: history)
                    }
                }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView(portfolioURL: store.fileURL, cacheURL: MarketCache.defaultURL)
                .environment(\.locale, Fmt.locale)
        }
    }
}

/// File and View menu items that act on the main window's state.
struct AppCommands: Commands {
    @FocusedObject private var ui: UIState?
    @AppStorage(SettingsKey.hideAmounts) private var hideAmounts = false

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Holding…") { ui?.showAddHolding = true }
                .keyboardShortcut("n")
                .disabled(ui == nil)
            Button("New Purchase…") {
                if let id = ui?.selection { ui?.addLotFor = HoldingRef(id: id) }
            }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(ui?.selection == nil)
            Button("New DCA Plan…") {
                if let id = ui?.selection { ui?.addPlanFor = HoldingRef(id: id) }
            }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(ui?.selection == nil)
        }
        CommandGroup(before: .toolbar) {
            Button("Holdings") { ui?.mode = .holdings }
                .keyboardShortcut("1")
                .disabled(ui == nil)
            Button("Calendar") { ui?.mode = .calendar }
                .keyboardShortcut("2")
                .disabled(ui == nil)
            Divider()
            Toggle("Hide Amounts", isOn: $hideAmounts)
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
        }
    }
}
