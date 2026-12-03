import Testing
import Foundation
@testable import AssetrackerCore

/// A mutable clock for tests.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var t: Date
    init(_ s: String) { t = DayKey.date(String(s.prefix(10)))!.addingTimeInterval(Self.seconds(s)) }
    private static func seconds(_ s: String) -> TimeInterval {
        // "yyyy-MM-dd HH:mm" → seconds after midnight
        let parts = s.dropFirst(11).split(separator: ":").compactMap { Double($0) }
        return parts.count == 2 ? parts[0] * 3600 + parts[1] * 60 : 0
    }
    var now: Date { lock.withLock { t } }
    func advance(_ s: TimeInterval) { lock.withLock { t += s } }
}

/// Records calls to a fake fetcher.
final class CallLog<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []
    func append(_ x: T) { lock.withLock { items.append(x) } }
    var all: [T] { lock.withLock { items } }
}

@MainActor
private func makeStore() -> (PortfolioStore, URL) {
    let url = FileManager.default.temporaryDirectory.appending(path: "assetracker-\(UUID()).json")
    return (PortfolioStore(fileURL: url), url)
}

@MainActor @Suite struct CacheTests {
    @Test func roundTripsQuotesBarsAndCoverage() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "assetracker-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: file) }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        do {
            let cache = MarketCache(url: file)
            cache.saveQuotes([Quote(symbol: "sh600519", name: "茅台", price: 1481.78, changePercent: nil, time: "20261202161448")], at: at)
            cache.saveBars("sh600519", [DailyBar(date: "2026-12-01", close: 10, changePercent: 0.01),
                                        DailyBar(date: "2026-12-02", close: 11, changePercent: nil)],
                           coverage: BarCoverage(from: "2026-11-15", to: "2026-12-02", attemptedAt: at))
        }
        // Reopen from disk.
        let cache = MarketCache(url: file)
        let q = try #require(cache.cachedQuotes()["sh600519"])
        #expect(q.quote.name == "茅台")
        #expect(q.quote.changePercent == nil)
        #expect(q.fetchedAt == at)
        #expect(cache.bars("sh600519", from: "2026-12-02", to: "2026-12-31")
                == [DailyBar(date: "2026-12-02", close: 11, changePercent: nil)])
        #expect(cache.coverage("sh600519") == BarCoverage(from: "2026-11-15", to: "2026-12-02", attemptedAt: at))
        #expect(cache.coverage("sz000001") == nil)
    }

    @Test func quoteRefreshIsThrottledPerSymbol() async {
        let (store, url) = makeStore()
        defer { try? FileManager.default.removeItem(at: url) }
        store.addHolding(code: "600519", market: .sh, lot: Lot(price: 1400, cost: 14000))
        let clock = FakeClock("2026-12-03 10:00")
        let calls = CallLog<[String]>()
        let cache = MarketCache(url: nil)
        let fetcher: QuoteBook.Fetcher = { syms in
            calls.append(syms)
            return GtimgQuoteAPI.parse(fixture).filter { syms.contains($0.key) }
        }
        let book = QuoteBook(fetcher: fetcher, cache: cache, now: { clock.now })

        await book.refresh(store)
        #expect(calls.all == [["sh600519"]])

        clock.advance(60)
        await book.refresh(store)
        #expect(calls.all.count == 1, "within 5 minutes: no fetch")
        #expect(book.nextRefreshAllowed(store) != nil)

        // A new holding is fetched on its own; the fresh one isn't refetched.
        store.addHolding(code: "000001", market: .sz, lot: Lot(price: 12, cost: 1200))
        await book.refresh(store)
        #expect(calls.all.last == ["sz000001"])

        clock.advance(240)
        await book.refresh(store)
        #expect(calls.all.last == ["sh600519"], "only the symbol older than 5 minutes")

        // A new QuoteBook on the same cache starts with cached prices and respects their age.
        let relaunched = QuoteBook(fetcher: fetcher, cache: cache, now: { clock.now })
        #expect(relaunched.price(for: store.holdings[0]) == 1481.78)
        await relaunched.refresh(store)
        #expect(calls.all.count == 3)
    }

    @Test func updatedAtIgnoresQuotesNoLongerHeld() async {
        let (store, url) = makeStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = FakeClock("2026-12-03 10:00")
        let cache = MarketCache(url: nil)
        let fetcher: QuoteBook.Fetcher = { syms in GtimgQuoteAPI.parse(fixture).filter { syms.contains($0.key) } }
        store.addHolding(code: "000001", market: .sz, lot: Lot(price: 12, cost: 1200))
        let book = QuoteBook(fetcher: fetcher, cache: cache, now: { clock.now })
        await book.refresh(store)
        let early = clock.now

        // sz000001 is sold; a later holding is fetched hours after.
        store.removeHolding(store.holdings[0].id)
        clock.advance(5 * 3600)
        store.addHolding(code: "600519", market: .sh, lot: Lot(price: 1400, cost: 14000))
        await book.refresh(store)

        // Relaunch while every held quote is fresh, so refresh fetches nothing.
        let relaunched = QuoteBook(fetcher: fetcher, cache: cache, now: { clock.now })
        await relaunched.refresh(store)
        #expect(relaunched.lastUpdated == early, "the raw cache still includes the sold symbol")
        #expect(relaunched.updatedAt(store) == clock.now)
    }
}
