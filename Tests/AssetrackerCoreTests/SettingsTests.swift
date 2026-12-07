import Testing
import Foundation
@testable import AssetrackerCore

@Suite struct SettingsTests {
    /// A Beijing-time instant, given as ISO 8601 with the +08:00 offset.
    private func bj(_ s: String) -> Date { ISO8601DateFormatter().date(from: s + "+08:00")! }

    @Test func tradingHours() {
        // 2026-12-07 is a Monday.
        #expect(!MarketHours.isTrading(bj("2026-12-07T09:14:59")))
        #expect(MarketHours.isTrading(bj("2026-12-07T09:15:00")))
        #expect(MarketHours.isTrading(bj("2026-12-07T11:29:00")))
        #expect(!MarketHours.isTrading(bj("2026-12-07T11:30:00")))
        #expect(!MarketHours.isTrading(bj("2026-12-07T12:30:00")))
        #expect(MarketHours.isTrading(bj("2026-12-07T13:00:00")))
        #expect(MarketHours.isTrading(bj("2026-12-07T15:04:00")))
        #expect(!MarketHours.isTrading(bj("2026-12-07T15:05:00")))
        #expect(MarketHours.isTrading(bj("2026-12-11T10:00:00")))   // Friday
        #expect(!MarketHours.isTrading(bj("2026-12-12T10:00:00")))  // Saturday
        #expect(!MarketHours.isTrading(bj("2026-12-13T10:00:00")))  // Sunday
    }

    @Test func tradingHoursIgnoreLocalTimeZone() {
        // 02:00 UTC Monday is 10:00 in Beijing; 20:00 UTC Sunday is 04:00 Monday in Beijing.
        let iso = ISO8601DateFormatter()
        #expect(MarketHours.isTrading(iso.date(from: "2026-12-07T02:00:00Z")!))
        #expect(!MarketHours.isTrading(iso.date(from: "2026-12-06T20:00:00Z")!))
    }

    @Test func refreshIntervals() {
        #expect(RefreshInterval.default == .thirtyMinutes)
        #expect(RefreshInterval.off.seconds == nil)
        #expect(RefreshInterval.off.quoteThrottle == 300)
        #expect(RefreshInterval.oneMinute.quoteThrottle == 60)
        #expect(RefreshInterval.fiveMinutes.quoteThrottle == 300)
        #expect(RefreshInterval.hour.quoteThrottle == 300)
        #expect(RefreshInterval.hour.seconds == 3600)
    }

    @Test func appearanceModes() {
        #expect(AppearanceMode.default == .system)
        #expect(AppearanceMode.allCases.map(\.rawValue) == ["system", "light", "dark"])
        #expect(AppearanceMode(rawValue: "sepia") == nil)
    }
}
