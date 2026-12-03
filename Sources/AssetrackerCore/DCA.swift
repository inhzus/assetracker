import Foundation

/// A DCA (dollar-cost averaging, 定投) plan: buy a holding on one weekday, every week or every other week.
/// Due purchases are turned into ordinary lots (tagged with the plan's id) once that day's close / NAV is known.
public struct DCAPlan: Codable, Identifiable, Hashable, Sendable {
    public enum SizeKind: String, Codable, CaseIterable, Sendable {
        /// A fixed CNY amount per purchase.
        case amount
        /// A fixed quantity (shares / fund units) per purchase.
        case quantity = "units"
    }

    /// What to do when a scheduled day has no trading (holiday, suspension).
    public enum NonTradingDayRule: String, Codable, CaseIterable, Sendable {
        case nextTradingDay
        case skip
    }

    /// How an amount-sized purchase is turned into a quantity.
    public enum Rounding: String, Codable, CaseIterable, Sendable {
        /// Spend exactly the amount (fractional shares / units).
        case exact
        /// The most whole lots that fit in the amount; nothing when one lot costs more.
        case down
        /// The nearest whole number of lots, which may go over the amount; nothing when that is 0 lots.
        case nearest
    }

    public var id: UUID
    /// Calendar weekday: 1 = Sunday … 6 = Friday, 7 = Saturday.
    public var weekday: Int
    /// 1 = every week, 2 = every other week.
    public var everyWeeks: Int
    public var sizeKind: SizeKind
    /// CNY per purchase for `.amount`, shares / units per purchase for `.quantity`.
    public var size: Double
    /// How `.amount` purchases round to whole lots; ignored for `.quantity`.
    public var rounding: Rounding
    /// Shares / units per lot for `rounding`, e.g. 100 for an A-share board lot (一手).
    public var lotSize: Double
    public var nonTradingDay: NonTradingDayRule
    /// First day the plan may buy (`yyyy-MM-dd`). Every-other-week plans count from the first matching weekday.
    public var start: String
    /// Last day the plan may buy, inclusive; nil = open-ended.
    public var end: String?
    public var isPaused: Bool
    /// The last scheduled day already handled (bought or skipped). Days up to here are never looked at again,
    /// so purchases that were edited or deleted stay that way.
    public var processedThrough: String

    public init(id: UUID = UUID(), weekday: Int = 6, everyWeeks: Int = 1, sizeKind: SizeKind = .amount,
                size: Double, rounding: Rounding = .exact, lotSize: Double = 100, nonTradingDay: NonTradingDayRule = .nextTradingDay, start: String,
                end: String? = nil, isPaused: Bool = false, processedThrough: String? = nil) {
        self.id = id
        self.weekday = weekday
        self.everyWeeks = everyWeeks
        self.sizeKind = sizeKind
        self.size = size
        self.rounding = rounding
        self.lotSize = lotSize
        self.nonTradingDay = nonTradingDay
        self.start = start
        self.end = end
        self.isPaused = isPaused
        self.processedThrough = processedThrough ?? DayKey.adding(-1, to: start)
    }

    private enum CodingKeys: String, CodingKey {
        case id, weekday, everyWeeks, sizeKind, size, rounding, lotSize, nonTradingDay, start, end, isPaused,
             processedThrough
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        weekday = try c.decode(Int.self, forKey: .weekday)
        everyWeeks = try c.decode(Int.self, forKey: .everyWeeks)
        sizeKind = try c.decode(SizeKind.self, forKey: .sizeKind)
        size = try c.decode(Double.self, forKey: .size)
        // Plans saved before rounding was configurable; `Holding` fills in the market's old default.
        rounding = try c.decodeIfPresent(Rounding.self, forKey: .rounding) ?? .exact
        lotSize = try c.decodeIfPresent(Double.self, forKey: .lotSize) ?? 100
        nonTradingDay = try c.decode(NonTradingDayRule.self, forKey: .nonTradingDay)
        start = try c.decode(String.self, forKey: .start)
        end = try c.decodeIfPresent(String.self, forKey: .end)
        isPaused = try c.decode(Bool.self, forKey: .isPaused)
        processedThrough = try c.decode(String.self, forKey: .processedThrough)
    }

    /// First day on or after `start` that falls on `weekday`.
    public var firstDay: String {
        var k = start
        for _ in 0..<7 {
            if let d = DayKey.date(k), DayKey.calendar.component(.weekday, from: d) == weekday { return k }
            k = DayKey.adding(1, to: k)
        }
        return start
    }

    /// Scheduled days after `after` through `through` (both `yyyy-MM-dd`), capped by `end`.
    public func scheduledDays(after: String, through: String) -> [String] {
        let step = 7 * max(1, everyWeeks)
        let limit = end.map { min($0, through) } ?? through
        var out: [String] = []
        var k = firstDay
        // Jump close to `after` instead of walking from the start of a long-running plan.
        if k <= after, let a = DayKey.date(after), let f = DayKey.date(k),
           let days = DayKey.calendar.dateComponents([.day], from: f, to: a).day {
            k = DayKey.adding((days / step) * step, to: k)
        }
        while k <= limit, out.count < 2000 {
            if k > after { out.append(k) }
            k = DayKey.adding(step, to: k)
        }
        return out
    }

    /// The next scheduled day not handled yet, or nil when the plan has ended.
    public var nextDay: String? {
        scheduledDays(after: processedThrough, through: end ?? "9999-12-31").first
    }

    public var isFinished: Bool { end != nil && nextDay == nil }

    /// Turns due scheduled days into lots using `bars` (oldest first).
    ///
    /// A day with a bar buys at its close. A day without a bar but with a later one wasn't a trading day: it is
    /// skipped or bought at the next trading day's close, per `nonTradingDay`. A day with no bar on or after it
    /// yet (today, the future, a fund NAV not published yet) stops the run; it stays pending for next time.
    ///
    /// Amount-sized purchases round to whole lots per `rounding`; a day that rounds to no lots is handled but
    /// buys nothing.
    public func run(bars: [DailyBar]) -> (lots: [Lot], processedThrough: String) {
        guard let last = bars.last?.date else { return ([], processedThrough) }
        var lots: [Lot] = []
        var cursor = processedThrough
        var i = 0
        for day in scheduledDays(after: processedThrough, through: last) {
            while i < bars.count, bars[i].date < day { i += 1 }
            guard i < bars.count else { break }
            let bar = bars[i]
            if bar.date == day || nonTradingDay == .nextTradingDay {
                if let lot = lot(at: bar) { lots.append(lot) }
            }
            cursor = day
        }
        return (lots, cursor)
    }

    private func lot(at bar: DailyBar) -> Lot? {
        guard bar.close > 0, size > 0, let day = DayKey.date(bar.date) else { return nil }
        let cost: Double
        if sizeKind == .quantity {
            cost = size * bar.close
        } else if rounding == .exact || lotSize <= 0 {
            cost = size
        } else {
            let lots = size / (bar.close * lotSize)
            // Tolerance so e.g. ¥1000 at 10.00 is exactly one lot despite floating-point error.
            let whole = rounding == .down ? (lots + 1e-9).rounded(.down) : lots.rounded()
            guard whole > 0 else { return nil }
            cost = whole * lotSize * bar.close
        }
        // Dated at the 15:00 close, China time.
        return Lot(date: day.addingTimeInterval(15 * 3600), price: bar.close, cost: cost, planID: id)
    }
}

/// Fills in due purchases for every active plan, using cached / fetched daily bars.
@MainActor
public enum DCARunner {
    public static func run(store: PortfolioStore, history: HistoryBook) async {
        for holding in store.holdings {
            let active = holding.plans.filter { !$0.isPaused && !$0.isFinished }
            guard let from = active.map({ DayKey.adding(1, to: $0.processedThrough) }).min(),
                  from < DayKey.key(.now) else { continue }
            let bars = await history.history(holding.symbol, from: from)
            for plan in active {
                let (lots, cursor) = plan.run(bars: bars)
                guard cursor != plan.processedThrough else { continue }
                store.applyPlanRun(holdingID: holding.id, planID: plan.id, lots: lots,
                                   from: plan.processedThrough, to: cursor)
            }
        }
    }
}
