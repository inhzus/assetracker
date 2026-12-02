import SwiftUI
import AsseCore

// Note: SwiftUI's `@State` is a macro whose plugin ships only with Xcode. This project builds
// with Command Line Tools, so view-local state uses `@StateObject` + `ObservableObject` instead.

@main
struct AsseTrackerApp: App {
    private let store = PortfolioStore()

    var body: some Scene {
        WindowGroup("AsseTracker") {
            ContentView()
                .environment(store)
                .frame(minWidth: 900, minHeight: 500)
        }
    }
}

struct ContentView: View {
    @Environment(PortfolioStore.self) private var store
    var body: some View {
        Text("\(store.holdings.count) holdings")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
