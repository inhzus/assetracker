import Foundation

/// Per-day earn/loss from daily bars plus the latest realtime quotes.
public enum DailyPnL {
    /// An earn/loss amount and the value it is measured against.
    public struct Entry: Equatable, Sendable {
        public var pnl: Double
        /// Value at the start of the period: previous close value, or cost on a lot's purchase day.
        public var base: Double

        public init(pnl: Double = 0, base: Double = 0) {
            self.pnl = pnl
            self.base = base
        }

        public var percent: Double? { base > 0 ? pnl / base : nil }

        public static func += (lhs: inout Entry, rhs: Entry) {
            lhs.pnl += rhs.pnl
            lhs.base += rhs.base
        }
    }

    /// Daily entries keyed by day key, plus the whole range as one entry.
    public struct Summary: Equatable, Sendable {
        public var days: [String: Entry]
        public var month: Entry

        public init(days: [String: Entry] = [:], month: Entry = Entry()) {
            self.days = days
            self.month = month
        }
    }

    /// Earn/loss per holding (by id) for each day in `from...to`. Holdings with no trading in range are absent.
    ///
    /// For each lot, its first trading day on or after the purchase date counts `close - cost` against the cost. Every
    /// later trading day counts the day's move, `quantity × close × r / (1 + r)`, against the previous close value
    /// `quantity × close / (1 + r)` (same formula as `PnL.dayChange`). The quote fills in its own day when history
    /// doesn't have that day yet (today). The range entry's base is each lot's base on its first day in range.
    public static func byHolding(holdings: [Holding], bars: [String: [DailyBar]], quotes: [String: Quote],
                                 from: String, to: String) -> [UUID: Summary] {
        var result: [UUID: Summary] = [:]
        for h in holdings where !h.lots.isEmpty {
            let series = Self.series(bars[h.symbol] ?? [], quote: quotes[h.symbol])
            guard !series.isEmpty else { continue }
            let dates = series.map(\.date)
            var summary = Summary()
            for lot in h.lots where lot.quantity > 0 {
                let purchaseDay = DayKey.key(lot.date)
                guard let first = dates.firstIndex(where: { $0 >= purchaseDay }) else { continue }
                var seenInRange = false
                for i in first..<series.count {
                    let bar = series[i]
                    guard bar.date >= from, bar.date <= to else { continue }
                    let entry: Entry
                    if i == first {
                        entry = Entry(pnl: lot.quantity * (bar.close - lot.price), base: lot.cost)
                    } else if let r = bar.changePercent, r > -1 {
                        let prev = lot.quantity * bar.close / (1 + r)
                        entry = Entry(pnl: lot.quantity * bar.close - prev, base: prev)
                    } else {
                        entry = Entry()
                    }
                    summary.days[bar.date, default: Entry()] += entry
                    summary.month.pnl += entry.pnl
                    if !seenInRange {
                        summary.month.base += entry.base
                        seenInRange = true
                    }
                }
            }
            if !summary.days.isEmpty { result[h.id] = summary }
        }
        return result
    }

    /// Sums summaries (e.g. every holding into the portfolio total).
    public static func combine<C: Collection>(_ items: C) -> Summary where C.Element == Summary {
        var out = Summary()
        for s in items {
            for (day, e) in s.days { out.days[day, default: Entry()] += e }
            out.month += s.month
        }
        return out
    }

    /// Portfolio earn/loss amount per day key in `from...to`. Days with no trading for any holding are absent.
    public static func compute(holdings: [Holding], bars: [String: [DailyBar]], quotes: [String: Quote],
                               from: String, to: String) -> [String: Double] {
        combine(byHolding(holdings: holdings, bars: bars, quotes: quotes, from: from, to: to).values)
            .days.mapValues(\.pnl)
    }

    /// History bars, plus the quote as a bar for its own day if history doesn't already cover that day.
    public static func series(_ bars: [DailyBar], quote: Quote?) -> [DailyBar] {
        var out = bars.sorted { $0.date < $1.date }
        if let q = quote, q.price > 0, let day = DayKey.fromQuoteTime(q.time),
           !out.contains(where: { $0.date == day }) {
            out.append(DailyBar(date: day, close: q.price, changePercent: q.changePercent))
            out.sort { $0.date < $1.date }
        }
        return out
    }
}
