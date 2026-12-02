import Foundation

public struct PnL: Equatable, Sendable {
    public var shares: Double
    public var invested: Double
    public var avgCost: Double
    public var price: Double?
    public var marketValue: Double?
    public var pnl: Double?
    public var pnlPercent: Double?
    /// Today's change in market value, derived from the quote's change percent.
    public var dayChange: Double?

    public init(lots: [Lot], price: Double?, changePercent: Double? = nil) {
        shares = lots.reduce(0) { $0 + $1.shares }
        invested = lots.reduce(0) { $0 + $1.amount }
        avgCost = shares > 0 ? invested / shares : 0
        if let price, price > 0 {
            self.price = price
            let mv = shares * price
            marketValue = mv
            pnl = mv - invested
            pnlPercent = invested > 0 ? (mv - invested) / invested : nil
            if let cp = changePercent, cp > -1 {
                // Value moved from mv / (1 + cp) to mv today.
                dayChange = mv * cp / (1 + cp)
            }
        } else {
            self.price = nil
        }
    }

    public struct Total: Equatable, Sendable {
        public var invested: Double
        public var marketValue: Double
        public var pnl: Double
        public var pnlPercent: Double?
        public var dayChange: Double
        /// Day change relative to yesterday's value of the holdings that reported a change.
        public var dayChangePercent: Double?
    }

    /// Portfolio total. Holdings without a price are excluded.
    public static func total(_ items: [PnL]) -> Total {
        let priced = items.filter { $0.marketValue != nil }
        let invested = priced.reduce(0) { $0 + $1.invested }
        let mv = priced.reduce(0) { $0 + ($1.marketValue ?? 0) }
        let pnl = mv - invested
        let changed = priced.filter { $0.dayChange != nil }
        let day = changed.reduce(0) { $0 + ($1.dayChange ?? 0) }
        let prevValue = changed.reduce(0) { $0 + ($1.marketValue ?? 0) } - day
        return Total(invested: invested, marketValue: mv, pnl: pnl,
                     pnlPercent: invested > 0 ? pnl / invested : nil,
                     dayChange: day,
                     dayChangePercent: prevValue > 0 && !changed.isEmpty ? day / prevValue : nil)
    }
}
