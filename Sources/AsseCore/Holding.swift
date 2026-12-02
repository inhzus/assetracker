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

    public init(id: UUID = UUID(), date: Date = .now, costPerUnit: Double, amount: Double) {
        self.id = id
        self.date = date
        self.costPerUnit = costPerUnit
        self.amount = amount
    }

    public var shares: Double { costPerUnit > 0 ? amount / costPerUnit : 0 }
}

public struct Holding: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var code: String
    public var market: Market
    public var name: String
    public var lots: [Lot]

    public init(id: UUID = UUID(), code: String, market: Market, name: String = "", lots: [Lot] = []) {
        self.id = id
        self.code = code
        self.market = market
        self.name = name
        self.lots = lots
    }

    /// Symbol used by the gtimg API, e.g. `sh600519`, `jj110022`.
    public var symbol: String { market.rawValue + code }
}
