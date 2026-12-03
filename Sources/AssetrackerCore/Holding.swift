import Foundation

public enum Market: String, Codable, CaseIterable, Sendable, Identifiable {
    case sh, sz, bj
    /// Off-exchange (场外) mutual fund, quoted via `jj` prefix.
    case fund = "jj"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sh: "上海 SH"
        case .sz: "深圳 SZ"
        case .bj: "北京 BJ"
        case .fund: "场外基金"
        }
    }

    /// What the quantity is called: shares for exchange-traded securities, units for funds.
    public var quantityNoun: String { self == .fund ? "units" : "shares" }
    public var quantityTitle: String { self == .fund ? "Units" : "Shares" }

    /// Default lot size for DCA rounding: the 100-share board lot (一手) for stocks / ETFs, 1 unit for funds.
    public var defaultLotSize: Double { self == .fund ? 1 : 100 }

    /// Infer the exchange for a 6-digit stock/ETF code.
    public static func inferExchange(for code: String) -> Market {
        switch code.first {
        case "6", "5", "9": .sh
        case "4", "8": .bj
        default: .sz
        }
    }
}

public struct Lot: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Purchase day, `yyyy-MM-dd` in China time (see `DayKey`).
    public var day: String
    /// Price per share / unit paid.
    public var price: Double
    /// Total paid for this purchase (CNY), rounded to the fen.
    public var cost: Double
    /// The DCA plan that generated this purchase; nil for purchases entered by hand.
    public var planID: UUID?

    public init(id: UUID = UUID(), day: String = DayKey.key(.now), price: Double, cost: Double, planID: UUID? = nil) {
        self.id = id
        self.day = day
        self.price = price
        self.cost = (cost * 100).rounded() / 100
        self.planID = planID
    }

    /// Shares (stocks / ETFs) or units (funds) bought.
    public var quantity: Double { price > 0 ? cost / price : 0 }
}

public struct Holding: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var code: String
    public var market: Market
    public var name: String
    public var lots: [Lot]
    /// DCA (定投) plans that add purchases on a schedule.
    public var plans: [DCAPlan]

    public init(id: UUID = UUID(), code: String, market: Market, name: String = "", lots: [Lot] = [],
                plans: [DCAPlan] = []) {
        self.id = id
        self.code = code
        self.market = market
        self.name = name
        self.lots = lots
        self.plans = plans
    }

    /// Symbol used by the gtimg API, e.g. `sh600519`, `jj110022`.
    public var symbol: String { market.rawValue + code }
}
