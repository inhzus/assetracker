import SwiftUI
import AsseCore

// Note: SwiftUI's `@State` is a macro whose plugin ships only with Xcode. This project builds
// with Command Line Tools, so view-local state uses `@StateObject` + `ObservableObject` instead.

@main
struct AsseTrackerApp: App {
    private let store: PortfolioStore = {
        // ASSETRACKER_DATA overrides the data file (used for GUI testing).
        if let path = ProcessInfo.processInfo.environment["ASSETRACKER_DATA"] {
            return PortfolioStore(fileURL: URL(fileURLWithPath: path))
        }
        return PortfolioStore()
    }()
    private let quotes = QuoteBook()

    var body: some Scene {
        WindowGroup("AsseTracker") {
            ContentView()
                .environment(store)
                .environment(quotes)
                .frame(minWidth: 1100, minHeight: 520)
        }
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh Prices") { Task { await quotes.refresh(store) } }
                    .keyboardShortcut("r")
            }
        }
    }
}
