import Foundation

public struct PnL: Equatable, Sendable {
    public var shares: Double
    public var invested: Double
    public var avgCost: Double
    public var price: Double?
    public var marketValue: Double?
    public var pnl: Double?
    public var pnlPercent: Double?

    public init(lots: [Lot], price: Double?) {
        shares = lots.reduce(0) { $0 + $1.shares }
        invested = lots.reduce(0) { $0 + $1.amount }
        avgCost = shares > 0 ? invested / shares : 0
        if let price, price > 0 {
            self.price = price
            let mv = shares * price
            marketValue = mv
            pnl = mv - invested
            pnlPercent = invested > 0 ? (mv - invested) / invested : nil
        } else {
            self.price = nil
        }
    }

    /// Portfolio total. Holdings without a price contribute their invested amount only.
    public static func total(_ items: [PnL]) -> (invested: Double, marketValue: Double, pnl: Double, pnlPercent: Double?) {
        let priced = items.filter { $0.marketValue != nil }
        let invested = priced.reduce(0) { $0 + $1.invested }
        let mv = priced.reduce(0) { $0 + ($1.marketValue ?? 0) }
        let pnl = mv - invested
        return (invested, mv, pnl, invested > 0 ? pnl / invested : nil)
    }
}
