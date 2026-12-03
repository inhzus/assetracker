import Foundation
import Observation

/// One trading day's closing price for a symbol.
public struct DailyBar: Equatable, Sendable {
    /// `yyyy-MM-dd` in China time.
    public var date: String
    /// Unadjusted close (stocks) or unit NAV (funds).
    public var close: Double
    /// Change vs the previous trading day, dividend-adjusted (0.01 = +1%). nil when unknown.
    public var changePercent: Double?

    public init(date: String, close: Double, changePercent: Double?) {
        self.date = date
        self.close = close
        self.changePercent = changePercent
    }
}

/// `yyyy-MM-dd` day keys in the China market time zone. Keys sort lexicographically by date.
public enum DayKey {
    public static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    public static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Start of the day (China time) for a key, or nil if malformed.
    public static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func adding(_ days: Int, to key: String) -> String {
        guard let d = date(key), let r = calendar.date(byAdding: .day, value: days, to: d) else { return key }
        return Self.key(r)
    }

    public static func monthStart(_ key: String) -> String { String(key.prefix(7)) + "-01" }

    public static func monthEnd(_ key: String) -> String {
        guard let d = date(monthStart(key)),
              let next = calendar.date(byAdding: .month, value: 1, to: d) else { return key }
        return adding(-1, to: Self.key(next))
    }

    /// Every day key from `from` through `to`, inclusive.
    public static func range(_ from: String, _ to: String) -> [String] {
        var out: [String] = []
        var k = from
        while k <= to, out.count < 4000 {
            out.append(k)
            k = adding(1, to: k)
        }
        return out
    }

    /// Converts a quote's raw time (`yyyyMMddHHmmss` or `yyyy-MM-dd`) into a day key.
    public static func fromQuoteTime(_ time: String) -> String? {
        if time.count >= 10, time.dropFirst(4).first == "-" {
            let k = String(time.prefix(10))
            return date(k) != nil ? k : nil
        }
        guard time.count >= 8, time.prefix(8).allSatisfy(\.isNumber) else { return nil }
        let c = Array(time)
        return "\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8]))"
    }
}

/// Daily k-line endpoint for exchange-traded symbols (`sh`/`sz`/`bj`).
public enum GtimgKlineAPI {
    public static func url(symbol: String, from: String, to: String, adjusted: Bool) -> URL {
        // The count caps how many bars come back; ~250 trading days a year.
        let days = max(30, min(2000, DayKey.range(from, to).count))
        return URL(string: "https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=\(symbol),day,\(from),\(to),\(days),\(adjusted ? "qfq" : "")")!
    }

    /// Returns `(date, close)` pairs from a response, oldest first.
    public static func parseCloses(_ data: Data, symbol: String) -> [(String, Double)] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let all = root["data"] as? [String: Any],
              let entry = all[symbol] as? [String: Any] else { return [] }
        let rows = (entry["qfqday"] as? [Any]) ?? (entry["day"] as? [Any]) ?? []
        return rows.compactMap { row in
            guard let r = row as? [Any], r.count > 2,
                  let date = r[0] as? String, let close = (r[2] as? String).flatMap(Double.init), close > 0
            else { return nil }
            return (date, close)
        }.sorted { $0.0 < $1.0 }
    }

    /// Unadjusted closes, with the change computed from forward-adjusted closes so ex-dividend days
    /// don't look like losses. The first bar has no predecessor and gets a nil change.
    public static func merge(raw: [(String, Double)], adjusted: [(String, Double)]) -> [DailyBar] {
        var change: [String: Double] = [:]
        for i in adjusted.indices.dropFirst() where adjusted[i - 1].1 > 0 {
            change[adjusted[i].0] = adjusted[i].1 / adjusted[i - 1].1 - 1
        }
        return raw.map { DailyBar(date: $0.0, close: $0.1, changePercent: change[$0.0]) }
    }

    public static func fetch(symbol: String, from: String, to: String) async throws -> [DailyBar] {
        // Look back a little so the first requested day has a predecessor to compute its change.
        let lookback = DayKey.adding(-15, to: from)
        async let raw = get(url(symbol: symbol, from: lookback, to: to, adjusted: false))
        async let adj = get(url(symbol: symbol, from: lookback, to: to, adjusted: true))
        let bars = merge(raw: parseCloses(try await raw, symbol: symbol),
                         adjusted: parseCloses(try await adj, symbol: symbol))
        return bars.filter { $0.date >= from && $0.date <= to }
    }

    private static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        return data
    }
}

/// Historical NAV endpoint for off-exchange funds.
public enum EastmoneyNavAPI {
    static let pageSize = 20 // the server caps page size at 20

    public static func url(code: String, from: String, to: String, page: Int) -> URL {
        URL(string: "https://api.fund.eastmoney.com/f10/lsjz?fundCode=\(code)&pageIndex=\(page)&pageSize=\(pageSize)&startDate=\(from)&endDate=\(to)")!
    }

    /// Returns the page's bars (oldest first) and the total row count.
    public static func parse(_ data: Data) -> (bars: [DailyBar], total: Int) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["Data"] as? [String: Any],
              let list = d["LSJZList"] as? [[String: Any]] else { return ([], 0) }
        let total = (root["TotalCount"] as? Int) ?? list.count
        let bars: [DailyBar] = list.compactMap { row in
            guard let date = row["FSRQ"] as? String,
                  let nav = (row["DWJZ"] as? String).flatMap(Double.init), nav > 0 else { return nil }
            let chg = (row["JZZZL"] as? String).flatMap(Double.init).map { $0 / 100 }
            return DailyBar(date: date, close: nav, changePercent: chg)
        }
        return (bars.sorted { $0.date < $1.date }, total)
    }

    public static func fetch(code: String, from: String, to: String) async throws -> [DailyBar] {
        var all: [DailyBar] = []
        var page = 1
        while page <= 100 {
            var req = URLRequest(url: url(code: code, from: from, to: to, page: page), timeoutInterval: 15)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.setValue("https://fundf10.eastmoney.com/", forHTTPHeaderField: "Referer")
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
            let (bars, total) = parse(data)
            all += bars
            if bars.isEmpty || page * pageSize >= total { break }
            page += 1
        }
        return all.sorted { $0.date < $1.date }
    }
}

/// Serves daily bars from the SQLite cache, fetching only date ranges not cached yet.
@MainActor
@Observable
public final class HistoryBook {
    /// `(symbol, from, to)` → bars in that inclusive range.
    public typealias Fetcher = @Sendable (String, String, String) async throws -> [DailyBar]

    /// Bars per symbol for the window last passed to `ensure`, oldest first. Never includes today.
    public private(set) var bars: [String: [DailyBar]] = [:]
    public private(set) var isLoading = false
    public private(set) var lastError: String?

    private let cache: MarketCache
    private let fetcher: Fetcher
    private let now: @Sendable () -> Date
    private let minInterval: TimeInterval

    /// Extra days loaded before the requested start, so lots bought just before it are handled right.
    public static let lookbackDays = 15

    public init(cache: MarketCache,
                fetcher: @escaping Fetcher = HistoryBook.defaultFetcher,
                now: @escaping @Sendable () -> Date = Date.init,
                minInterval: TimeInterval = 300) {
        self.cache = cache
        self.fetcher = fetcher
        self.now = now
        self.minInterval = minInterval
    }

    public static let defaultFetcher: Fetcher = { symbol, from, to in
        if symbol.hasPrefix(Market.fund.rawValue) {
            try await EastmoneyNavAPI.fetch(code: String(symbol.dropFirst(2)), from: from, to: to)
        } else {
            try await GtimgKlineAPI.fetch(symbol: symbol, from: from, to: to)
        }
    }

    struct Gap { var symbol: String; var from: String; var to: String; var isTail: Bool }

    /// Makes sure bars from `from` (minus a short lookback) through yesterday are cached for each symbol,
    /// then publishes them in `bars`. Past days are fetched once; today's partial bar is never stored.
    public func ensure(_ symbols: [String], from: String) async {
        let today = DayKey.key(now())
        let yesterday = DayKey.adding(-1, to: today)
        let start = DayKey.adding(-Self.lookbackDays, to: from)
        let symbols = Array(Set(symbols)).sorted()

        var gaps: [Gap] = []
        for s in symbols {
            guard let cov = cache.coverage(s) else {
                gaps.append(Gap(symbol: s, from: start, to: yesterday, isTail: true))
                continue
            }
            if start < cov.from {
                gaps.append(Gap(symbol: s, from: start, to: DayKey.adding(-1, to: cov.from), isTail: false))
            }
            if cov.to < yesterday, now().timeIntervalSince(cov.attemptedAt) >= minInterval {
                gaps.append(Gap(symbol: s, from: DayKey.adding(1, to: cov.to), to: yesterday, isTail: true))
            }
        }
        gaps.removeAll { $0.from > $0.to }

        if !gaps.isEmpty {
            isLoading = true
            defer { isLoading = false }
            let fetcher = self.fetcher
            let results = await withTaskGroup(of: (Gap, Result<[DailyBar], any Error>).self) { group in
                for g in gaps {
                    group.addTask {
                        do { return (g, .success(try await fetcher(g.symbol, g.from, g.to))) }
                        catch { return (g, .failure(error)) }
                    }
                }
                var out: [(Gap, Result<[DailyBar], any Error>)] = []
                for await r in group { out.append(r) }
                return out
            }
            var failed: [String] = []
            let attempted = now()
            for (g, result) in results.sorted(by: { $0.0.from < $1.0.from }) {
                switch result {
                case .failure:
                    failed.append(g.symbol)
                case .success(let fetched):
                    let kept = fetched.filter { $0.date >= g.from && $0.date <= g.to && $0.date < today }
                    apply(g, kept, attempted: attempted)
                }
            }
            let names = Array(Set(failed)).sorted().map { $0.uppercased() }
            lastError = names.isEmpty ? nil : "History fetch failed for: \(names.joined(separator: ", "))"
        }

        var loaded: [String: [DailyBar]] = [:]
        for s in symbols { loaded[s] = cache.bars(s, from: start, to: yesterday) }
        bars = loaded
    }

    private func apply(_ g: Gap, _ fetched: [DailyBar], attempted: Date) {
        let old = cache.coverage(g.symbol)
        let newFrom = min(old?.from ?? g.from, g.from)
        var newTo = old?.to ?? DayKey.adding(-1, to: g.from)
        if g.isTail {
            // Exchange bars for past days are final once the day is over. Fund NAVs can be published
            // a day or two late, so only trust the range up to the last NAV we actually got.
            let isFund = g.symbol.hasPrefix(Market.fund.rawValue)
            let reached = isFund ? (fetched.last?.date ?? newTo) : g.to
            newTo = max(newTo, reached)
        }
        cache.saveBars(g.symbol, fetched,
                       coverage: BarCoverage(from: newFrom, to: newTo,
                                             attemptedAt: g.isTail ? attempted : (old?.attemptedAt ?? attempted)))
    }
}
