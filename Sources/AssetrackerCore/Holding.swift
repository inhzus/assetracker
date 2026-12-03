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
    public var date: Date
    public var costPerUnit: Double
    /// Total money invested in this buy (CNY).
    public var amount: Double
    /// The regular investment plan that generated this buy; nil for buys entered by hand.
    public var planID: UUID?

    public init(id: UUID = UUID(), date: Date = .now, costPerUnit: Double, amount: Double, planID: UUID? = nil) {
        self.id = id
        self.date = date
        self.costPerUnit = costPerUnit
        self.amount = amount
        self.planID = planID
    }

    public var shares: Double { costPerUnit > 0 ? amount / costPerUnit : 0 }
}

public struct Holding: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var code: String
    public var market: Market
    public var name: String
    public var lots: [Lot]
    /// Regular investment (定投) plans that add buys on a schedule.
    public var plans: [InvestmentPlan]

    public init(id: UUID = UUID(), code: String, market: Market, name: String = "", lots: [Lot] = [],
                plans: [InvestmentPlan] = []) {
        self.id = id
        self.code = code
        self.market = market
        self.name = name
        self.lots = lots
        self.plans = plans
    }

    private enum CodingKeys: String, CodingKey { case id, code, market, name, lots, plans }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        code = try c.decode(String.self, forKey: .code)
        market = try c.decode(Market.self, forKey: .market)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        lots = try c.decodeIfPresent([Lot].self, forKey: .lots) ?? []
        // Portfolios saved before plans existed have no `plans` key.
        plans = try c.decodeIfPresent([InvestmentPlan].self, forKey: .plans) ?? []
    }

    /// Symbol used by the gtimg API, e.g. `sh600519`, `jj110022`.
    public var symbol: String { market.rawValue + code }
}
