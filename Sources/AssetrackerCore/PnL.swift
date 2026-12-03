import Foundation

public struct PnL: Equatable, Sendable {
    public var quantity: Double
    public var costBasis: Double
    public var avgCost: Double
    public var price: Double?
    public var marketValue: Double?
    public var pnl: Double?
    public var pnlPercent: Double?
    /// Today's change in market value, derived from the quote's change percent.
    public var dayChange: Double?

    public init(lots: [Lot], price: Double?, changePercent: Double? = nil) {
        quantity = lots.reduce(0) { $0 + $1.quantity }
        costBasis = lots.reduce(0) { $0 + $1.cost }
        avgCost = quantity > 0 ? costBasis / quantity : 0
        if let price, price > 0 {
            self.price = price
            let mv = quantity * price
            marketValue = mv
            pnl = mv - costBasis
            pnlPercent = costBasis > 0 ? (mv - costBasis) / costBasis : nil
            if let cp = changePercent, cp > -1 {
                // Value moved from mv / (1 + cp) to mv today.
                dayChange = mv * cp / (1 + cp)
            }
        } else {
            self.price = nil
        }
    }

    public struct Total: Equatable, Sendable {
        public var costBasis: Double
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
        let costBasis = priced.reduce(0) { $0 + $1.costBasis }
        let mv = priced.reduce(0) { $0 + ($1.marketValue ?? 0) }
        let pnl = mv - costBasis
        let changed = priced.filter { $0.dayChange != nil }
        let day = changed.reduce(0) { $0 + ($1.dayChange ?? 0) }
        let prevValue = changed.reduce(0) { $0 + ($1.marketValue ?? 0) } - day
        return Total(costBasis: costBasis, marketValue: mv, pnl: pnl,
                     pnlPercent: costBasis > 0 ? pnl / costBasis : nil,
                     dayChange: day,
                     dayChangePercent: prevValue > 0 && !changed.isEmpty ? day / prevValue : nil)
    }
}
