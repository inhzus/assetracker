import Testing
import Foundation
@testable import AsseCore

@Suite struct PnLTests {
    @Test func singleLot() {
        let p = PnL(lots: [Lot(costPerUnit: 10, amount: 1000)], price: 12)
        #expect(p.shares == 100)
        #expect(p.avgCost == 10)
        #expect(p.marketValue == 1200)
        #expect(p.pnl == 200)
        #expect(abs(p.pnlPercent! - 0.2) < 1e-12)
    }

    @Test func multiLotAverageCost() {
        // 100 shares @10 + 50 shares @20 = 150 shares, 2000 invested
        let p = PnL(lots: [Lot(costPerUnit: 10, amount: 1000), Lot(costPerUnit: 20, amount: 1000)], price: 12)
        #expect(p.shares == 150)
        #expect(abs(p.avgCost - 2000.0 / 150) < 1e-12)
        #expect(abs(p.pnl! - (-200)) < 1e-9)
        #expect(abs(p.pnlPercent! - (-0.1)) < 1e-12)
    }

    @Test func missingPrice() {
        let p = PnL(lots: [Lot(costPerUnit: 10, amount: 1000)], price: nil)
        #expect(p.marketValue == nil && p.pnl == nil && p.pnlPercent == nil)
        #expect(PnL(lots: [Lot(costPerUnit: 10, amount: 1000)], price: 0).pnl == nil)
    }

    @Test func total() {
        let a = PnL(lots: [Lot(costPerUnit: 10, amount: 1000)], price: 12)   // +200
        let b = PnL(lots: [Lot(costPerUnit: 5, amount: 500)], price: 4)      // -100
        let c = PnL(lots: [Lot(costPerUnit: 1, amount: 999)], price: nil)    // excluded
        let t = PnL.total([a, b, c])
        #expect(t.invested == 1500)
        #expect(t.pnl == 100)
    }

    @Test func inferExchange() {
        #expect(Market.inferExchange(for: "600519") == .sh)
        #expect(Market.inferExchange(for: "510300") == .sh)
        #expect(Market.inferExchange(for: "000001") == .sz)
        #expect(Market.inferExchange(for: "300750") == .sz)
        #expect(Market.inferExchange(for: "830799") == .bj)
    }
}

@Suite struct StoreTests {
    @MainActor @Test func persistsAndMergesSameSymbol() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "asse-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s = PortfolioStore(fileURL: url)
        let id = s.addHolding(code: "600519", market: .sh, lot: Lot(costPerUnit: 1400, amount: 14000))
        s.addHolding(code: "600519", market: .sh, lot: Lot(costPerUnit: 1500, amount: 15000))
        s.addHolding(code: "000001", market: .fund, lot: Lot(costPerUnit: 1, amount: 100))
        #expect(s.holdings.count == 2)
        #expect(s.holdings.first { $0.id == id }?.lots.count == 2)

        let reloaded = PortfolioStore(fileURL: url)
        #expect(reloaded.holdings == s.holdings)
    }
}
