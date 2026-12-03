import Testing
import Foundation
@testable import AssetrackerCore

private func day(_ k: String, hour: Double = 10) -> Date { DayKey.date(k)!.addingTimeInterval(hour * 3600) }

@Suite struct DailyPnLTests {
    // Mon 11-30, Tue 12-01, Wed 12-02 (history); Thu 12-03 comes from the quote.
    let bars = [
        DailyBar(date: "2026-11-30", close: 10, changePercent: 0),
        DailyBar(date: "2026-12-01", close: 11, changePercent: 0.1),
        DailyBar(date: "2026-12-02", close: 9.9, changePercent: -0.1),
    ]
    let quote = Quote(symbol: "sh600000", name: "X", price: 10.89, changePercent: 0.1, time: "20261203100000")

    func holding(_ lots: [Lot]) -> Holding { Holding(code: "600000", market: .sh, lots: lots) }

    @Test func heldLotEarnsDailyMoves() {
        let h = holding([Lot(date: day("2026-11-20"), price: 10, cost: 1000)]) // 100 shares
        let r = DailyPnL.compute(holdings: [h], bars: [h.symbol: bars], quotes: [h.symbol: quote],
                                 from: "2026-12-01", to: "2026-12-31")
        #expect(r.keys.sorted() == ["2026-12-01", "2026-12-02", "2026-12-03"])
        #expect(abs(r["2026-12-01"]! - 100) < 1e-9)   // 10 → 11
        #expect(abs(r["2026-12-02"]! - -110) < 1e-9)  // 11 → 9.9
        #expect(abs(r["2026-12-03"]! - 99) < 1e-9)    // 9.9 → 10.89 (quote)
        // Days add up to the move over the month.
        let monthTotal: Double = r.values.reduce(0, +)
        let expected: Double = 100 * (10.89 - 10)
        #expect(abs(monthTotal - expected) < 1e-9)
    }

    @Test func buyDayCountsCloseMinusCost() {
        let h = holding([Lot(date: day("2026-12-02"), price: 10.5, cost: 1050)]) // 100 shares
        let r = DailyPnL.compute(holdings: [h], bars: [h.symbol: bars], quotes: [h.symbol: quote],
                                 from: "2026-12-01", to: "2026-12-31")
        #expect(r["2026-12-01"] == nil)
        #expect(abs(r["2026-12-02"]! - 100 * (9.9 - 10.5)) < 1e-9)
        #expect(abs(r["2026-12-03"]! - 99) < 1e-9)
    }

    @Test func weekendBuyStartsOnNextTradingDay() {
        let h = holding([Lot(date: day("2026-11-29"), price: 9, cost: 900)]) // Sunday
        let r = DailyPnL.compute(holdings: [h], bars: [h.symbol: bars], quotes: [:],
                                 from: "2026-11-01", to: "2026-11-30")
        #expect(abs(r["2026-11-30"]! - 100) < 1e-9) // 100 × (10 − 9)
    }

    @Test func fundQuoteMatchingHistoryIsNotDoubleCounted() {
        let h = Holding(code: "110022", market: .fund,
                        lots: [Lot(date: day("2026-11-01"), price: 1, cost: 100)])
        let navs = [DailyBar(date: "2026-12-01", close: 1.0, changePercent: 0),
                    DailyBar(date: "2026-12-02", close: 1.1, changePercent: 0.1)]
        let q = Quote(symbol: "jj110022", name: "F", price: 1.1, changePercent: 0.1, time: "2026-12-02")
        let r = DailyPnL.compute(holdings: [h], bars: [h.symbol: navs], quotes: [h.symbol: q],
                                 from: "2026-12-01", to: "2026-12-31")
        #expect(r.keys.sorted() == ["2026-12-01", "2026-12-02"])
        #expect(abs(r["2026-12-02"]! - 10) < 1e-9)
    }

    @Test func percentsUseDayStartValue() {
        let held = holding([Lot(date: day("2026-11-20"), price: 10, cost: 1000)])
        let r = DailyPnL.byHolding(holdings: [held], bars: [held.symbol: bars], quotes: [held.symbol: quote],
                                   from: "2026-12-01", to: "2026-12-31")[held.id]!
        #expect(abs(r.days["2026-12-01"]!.percent! - 0.1) < 1e-9)
        #expect(abs(r.days["2026-12-02"]!.percent! - -0.1) < 1e-9)
        // Month: 10 → 10.89 against the 11-30 close value of 1000.
        #expect(abs(r.month.pnl - 89) < 1e-9)
        #expect(abs(r.month.base - 1000) < 1e-9)
        #expect(abs(r.month.percent! - 0.089) < 1e-9)

        let bought = holding([Lot(date: day("2026-12-02"), price: 10.5, cost: 1050)])
        let b = DailyPnL.byHolding(holdings: [bought], bars: [bought.symbol: bars], quotes: [:],
                                   from: "2026-12-01", to: "2026-12-31")[bought.id]!
        #expect(abs(b.days["2026-12-02"]!.percent! - (9.9 - 10.5) / 10.5) < 1e-9)
        #expect(abs(b.month.base - 1050) < 1e-9)
    }

    @Test func combineSumsHoldings() {
        let a = holding([Lot(date: day("2026-11-20"), price: 10, cost: 1000)])
        let f = Holding(code: "110022", market: .fund, lots: [Lot(date: day("2026-11-01"), price: 1, cost: 100)])
        let navs = [DailyBar(date: "2026-12-01", close: 1.0, changePercent: 0),
                    DailyBar(date: "2026-12-02", close: 1.1, changePercent: 0.1)]
        let none = Holding(code: "000001", market: .sz, lots: [Lot(date: day("2026-11-01"), price: 1, cost: 1)])
        let by = DailyPnL.byHolding(holdings: [a, f, none], bars: [a.symbol: bars, f.symbol: navs], quotes: [:],
                                    from: "2026-12-01", to: "2026-12-31")
        #expect(Set(by.keys) == [a.id, f.id])
        let total = DailyPnL.combine(by.values)
        let d = total.days["2026-12-02"]!
        #expect(abs(d.pnl - (-110 + 10)) < 1e-9)
        #expect(abs(d.base - (1100 + 100)) < 1e-9)
        #expect(abs(d.percent! - (-100.0 / 1200)) < 1e-9)
        #expect(abs(total.month.pnl - (by[a.id]!.month.pnl + by[f.id]!.month.pnl)) < 1e-9)
    }

    @Test func monthBucketsSumDaysAgainstMonthStartValue() {
        let held = holding([Lot(date: day("2026-11-20"), price: 10, cost: 1000)])
        let r = DailyPnL.byHolding(holdings: [held], bars: [held.symbol: bars], quotes: [held.symbol: quote],
                                   from: "2026-11-01", to: "2026-12-31", by: .month)[held.id]!
        #expect(r.days.keys.sorted() == ["2026-11-01", "2026-12-01"])
        // November: the purchase day, close 10 vs cost 10.
        #expect(abs(r.days["2026-11-01"]!.pnl) < 1e-9)
        #expect(abs(r.days["2026-11-01"]!.base - 1000) < 1e-9)
        // December: 10 → 10.89 against the 11-30 close value.
        #expect(abs(r.days["2026-12-01"]!.pnl - 89) < 1e-9)
        #expect(abs(r.days["2026-12-01"]!.base - 1000) < 1e-9)
        #expect(abs(r.month.base - 1000) < 1e-9)

        let bought = holding([Lot(date: day("2026-12-02"), price: 10.5, cost: 1050)])
        let b = DailyPnL.byHolding(holdings: [bought], bars: [bought.symbol: bars], quotes: [bought.symbol: quote],
                                   from: "2026-11-01", to: "2026-12-31", by: .month)[bought.id]!
        #expect(b.days.keys.sorted() == ["2026-12-01"])
        #expect(abs(b.days["2026-12-01"]!.pnl - (100 * (9.9 - 10.5) + 99)) < 1e-9)
        #expect(abs(b.days["2026-12-01"]!.base - 1050) < 1e-9)
    }

    @Test func yearBucketsSplitAtYearBoundary() {
        let bars = [DailyBar(date: "2026-12-30", close: 10, changePercent: 0),
                    DailyBar(date: "2026-12-31", close: 11, changePercent: 0.1),
                    DailyBar(date: "2027-01-04", close: 12.1, changePercent: 0.1)]
        let h = holding([Lot(date: day("2026-12-01"), price: 10, cost: 1000)])
        let r = DailyPnL.byHolding(holdings: [h], bars: [h.symbol: bars], quotes: [:],
                                   from: "2026-01-01", to: "2027-12-31", by: .year)[h.id]!
        #expect(r.days.keys.sorted() == ["2026-01-01", "2027-01-01"])
        #expect(abs(r.days["2026-01-01"]!.pnl - 100) < 1e-9)
        #expect(abs(r.days["2026-01-01"]!.base - 1000) < 1e-9)
        #expect(abs(r.days["2027-01-01"]!.pnl - 110) < 1e-9)
        #expect(abs(r.days["2027-01-01"]!.base - 1100) < 1e-9)
        #expect(abs(r.month.pnl - 210) < 1e-9)
    }
}
