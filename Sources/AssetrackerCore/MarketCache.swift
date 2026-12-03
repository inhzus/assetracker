import Foundation

/// The date range of daily bars already fetched for a symbol, and when the tail was last checked.
public struct BarCoverage: Equatable, Sendable {
    /// First day (inclusive) whose bars are cached; `yyyy-MM-dd`.
    public var from: String
    /// Last day (inclusive) whose bars are known to be final; `yyyy-MM-dd`.
    public var to: String
    /// When we last asked the backend for bars after `to`.
    public var attemptedAt: Date

    public init(from: String, to: String, attemptedAt: Date) {
        self.from = from
        self.to = to
        self.attemptedAt = attemptedAt
    }
}

public struct CachedQuote: Equatable, Sendable {
    public var quote: Quote
    public var fetchedAt: Date
}

/// SQLite-backed cache for backend responses: realtime quotes and daily history bars.
@MainActor
public final class MarketCache {
    private let db: SQLiteDB

    /// Opens the cache at `url`, or in memory when `url` is nil. If the file can't be opened, it falls
    /// back to an in-memory database so the app keeps working (just without persistence).
    public init(url: URL? = MarketCache.defaultURL) {
        var opened: SQLiteDB?
        if let url {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            opened = try? SQLiteDB(path: url.path)
            if let db = opened, (try? Self.migrate(db)) == nil {
                // Corrupt or incompatible file: start over.
                opened = nil
                try? FileManager.default.removeItem(at: url)
                opened = try? SQLiteDB(path: url.path)
                if let db = opened, (try? Self.migrate(db)) == nil { opened = nil }
            }
        }
        if opened == nil {
            opened = try! SQLiteDB(path: ":memory:")
            try! Self.migrate(opened!)
        }
        db = opened!
    }

    /// `ASSETRACKER_CACHE` overrides the location; default is next to the portfolio in Application Support.
    public nonisolated static var defaultURL: URL {
        if let path = ProcessInfo.processInfo.environment["ASSETRACKER_CACHE"] {
            return URL(fileURLWithPath: path)
        }
        return PortfolioStore.defaultURL.deletingLastPathComponent().appending(path: "cache.sqlite")
    }

    private static func migrate(_ db: SQLiteDB) throws {
        try db.exec("PRAGMA journal_mode = WAL")
        if db.userVersion < 1 {
            try db.transaction {
                try db.exec("""
                CREATE TABLE IF NOT EXISTS quotes(
                    symbol TEXT PRIMARY KEY, name TEXT NOT NULL, price REAL NOT NULL,
                    change_pct REAL, time TEXT NOT NULL, fetched_at REAL NOT NULL);
                CREATE TABLE IF NOT EXISTS daily_bars(
                    symbol TEXT NOT NULL, date TEXT NOT NULL, close REAL NOT NULL, change_pct REAL,
                    PRIMARY KEY(symbol, date)) WITHOUT ROWID;
                CREATE TABLE IF NOT EXISTS bar_coverage(
                    symbol TEXT PRIMARY KEY, from_date TEXT NOT NULL, to_date TEXT NOT NULL,
                    attempted_at REAL NOT NULL);
                """)
                try db.setUserVersion(1)
            }
        }
        if db.userVersion < 2 {
            // Blocked responses used to be cached as "no trading days"; forget coverage with no bars behind it.
            try db.transaction {
                try db.exec("DELETE FROM bar_coverage WHERE symbol NOT IN (SELECT DISTINCT symbol FROM daily_bars)")
                try db.setUserVersion(2)
            }
        }
    }

    // MARK: Quotes

    public func cachedQuotes() -> [String: CachedQuote] {
        let rows = (try? db.query("SELECT symbol, name, price, change_pct, time, fetched_at FROM quotes") { s in
            CachedQuote(quote: Quote(symbol: s.text(0), name: s.text(1), price: s.double(2),
                                     changePercent: s.optionalDouble(3), time: s.text(4)),
                        fetchedAt: Date(timeIntervalSince1970: s.double(5)))
        }) ?? []
        return Dictionary(rows.map { ($0.quote.symbol, $0) }, uniquingKeysWith: { _, b in b })
    }

    public func saveQuotes(_ quotes: some Collection<Quote>, at date: Date) {
        try? db.transaction {
            let s = try db.prepare("INSERT OR REPLACE INTO quotes VALUES (?, ?, ?, ?, ?, ?)")
            for q in quotes {
                try s.bind([.text(q.symbol), .text(q.name), .double(q.price), .optional(q.changePercent),
                            .text(q.time), .double(date.timeIntervalSince1970)])
                while try s.step() {}
            }
        }
    }

    // MARK: Daily bars

    /// Cached bars for `symbol` with `from <= date <= to`, oldest first.
    public func bars(_ symbol: String, from: String, to: String) -> [DailyBar] {
        (try? db.query("SELECT date, close, change_pct FROM daily_bars WHERE symbol = ? AND date >= ? AND date <= ? ORDER BY date",
                       [.text(symbol), .text(from), .text(to)]) { s in
            DailyBar(date: s.text(0), close: s.double(1), changePercent: s.optionalDouble(2))
        }) ?? []
    }

    public func coverage(_ symbol: String) -> BarCoverage? {
        (try? db.query("SELECT from_date, to_date, attempted_at FROM bar_coverage WHERE symbol = ?", [.text(symbol)]) { s in
            BarCoverage(from: s.text(0), to: s.text(1), attemptedAt: Date(timeIntervalSince1970: s.double(2)))
        })?.first
    }

    /// Upserts bars and replaces the coverage record in one transaction.
    public func saveBars(_ symbol: String, _ bars: [DailyBar], coverage: BarCoverage) {
        try? db.transaction {
            let s = try db.prepare("INSERT OR REPLACE INTO daily_bars VALUES (?, ?, ?, ?)")
            for b in bars {
                try s.bind([.text(symbol), .text(b.date), .double(b.close), .optional(b.changePercent)])
                while try s.step() {}
            }
            try db.run("INSERT OR REPLACE INTO bar_coverage VALUES (?, ?, ?, ?)",
                       [.text(symbol), .text(coverage.from), .text(coverage.to),
                        .double(coverage.attemptedAt.timeIntervalSince1970)])
        }
    }
}
