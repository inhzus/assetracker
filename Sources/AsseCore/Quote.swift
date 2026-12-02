import Foundation
import Observation

public struct Quote: Equatable, Sendable {
    public var symbol: String
    public var name: String
    /// Current price (stocks) or latest unit NAV (funds).
    public var price: Double
    public var changePercent: Double?
    /// Raw time from the API: `yyyyMMddHHmmss` for stocks, `yyyy-MM-dd` NAV date for funds.
    public var time: String

    public init(symbol: String, name: String, price: Double, changePercent: Double?, time: String) {
        self.symbol = symbol
        self.name = name
        self.price = price
        self.changePercent = changePercent
        self.time = time
    }

    /// Human-readable time: `2026-12-02 16:14` for stocks, `2026-12-02` for funds.
    public var displayTime: String {
        guard time.count == 14, time.allSatisfy(\.isNumber) else { return time }
        let c = Array(time)
        return "\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8])) \(String(c[8..<10])):\(String(c[10..<12]))"
    }
}

/// Parser and client for Tencent's `qt.gtimg.cn` quote endpoint.
public enum GtimgQuoteAPI {
    public static func url(for symbols: [String]) -> URL {
        URL(string: "https://qt.gtimg.cn/q=" + symbols.joined(separator: ","))!
    }

    /// The endpoint responds in GBK; decode as GB18030 (a superset).
    public static func decode(_ data: Data) -> String {
        let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: enc)) ?? String(decoding: data, as: UTF8.self)
    }

    /// Parses lines like `v_sh600519="1~贵州茅台~600519~1481.78~...";`.
    /// Unknown symbols (`v_pv_none_match="1";`) and malformed lines are skipped.
    public static func parse(_ text: String) -> [String: Quote] {
        var result: [String: Quote] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("v_"), let eq = line.firstIndex(of: "=") else { continue }
            let symbol = String(line[line.index(line.startIndex, offsetBy: 2)..<eq])
            let body = line[line.index(after: eq)...].trimmingCharacters(in: CharacterSet(charactersIn: "\";"))
            let f = body.components(separatedBy: "~")
            if let q = symbol.hasPrefix("jj") ? parseFund(symbol, f) : parseStock(symbol, f) {
                result[symbol] = q
            }
        }
        return result
    }

    static func parseStock(_ symbol: String, _ f: [String]) -> Quote? {
        guard f.count > 32, let current = Double(f[3]) else { return nil }
        // Suspended / pre-open stocks report 0; fall back to the previous close.
        let price = current > 0 ? current : (Double(f[4]) ?? 0)
        guard price > 0 else { return nil }
        return Quote(symbol: symbol, name: f[1], price: price, changePercent: Double(f[32]).map { $0 / 100 }, time: f[30])
    }

    static func parseFund(_ symbol: String, _ f: [String]) -> Quote? {
        guard f.count > 8, let nav = Double(f[5]), nav > 0 else { return nil }
        return Quote(symbol: symbol, name: f[1], price: nav, changePercent: Double(f[7]).map { $0 / 100 }, time: f[8])
    }

    public static func fetch(_ symbols: [String]) async throws -> [String: Quote] {
        guard !symbols.isEmpty else { return [:] }
        var req = URLRequest(url: url(for: symbols), timeoutInterval: 10)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        return parse(decode(data))
    }
}

@MainActor
@Observable
public final class QuoteBook {
    public typealias Fetcher = @Sendable ([String]) async throws -> [String: Quote]

    public private(set) var quotes: [String: Quote] = [:]
    public private(set) var isLoading = false
    public private(set) var lastUpdated: Date?
    public private(set) var lastError: String?
    private let fetcher: Fetcher

    public init(fetcher: @escaping Fetcher = GtimgQuoteAPI.fetch) {
        self.fetcher = fetcher
    }

    public func price(for h: Holding) -> Double? { quotes[h.symbol]?.price }

    /// Fetches all symbols in one request. On failure, previous quotes are kept.
    /// Fills in empty holding names from the quote.
    public func refresh(_ store: PortfolioStore) async {
        let symbols = Array(Set(store.holdings.map(\.symbol))).sorted()
        guard !symbols.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fresh = try await fetcher(symbols)
            quotes.merge(fresh) { _, new in new }
            lastUpdated = .now
            let missing = symbols.filter { fresh[$0] == nil }
            lastError = missing.isEmpty ? nil : "No quote for: \(missing.map { $0.uppercased() }.joined(separator: ", "))"
            for h in store.holdings where h.name.isEmpty {
                if let name = fresh[h.symbol]?.name, !name.isEmpty { store.setName(name, for: h.id) }
            }
        } catch {
            lastError = "Quote refresh failed: \(error.localizedDescription)"
        }
    }
}
