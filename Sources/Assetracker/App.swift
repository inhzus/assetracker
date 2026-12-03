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
            CommandGroup(after: .toolbar) {
                Button("Refresh Prices") {
                    Task {
                        await quotes.refresh(store)
                        await PlanRunner.run(store: store, history: history)
                    }
                }
                    .keyboardShortcut("r")
            }
        }
    }
}
