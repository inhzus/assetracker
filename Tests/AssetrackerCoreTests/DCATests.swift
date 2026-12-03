import Testing
import Foundation
@testable import AssetrackerCore

/// Weekday bars (Mon–Fri) from `from` through `to`, close = 10, minus `closed` days.
private func bars(_ from: String, _ to: String, closed: Set<String> = [], close: Double = 10) -> [DailyBar] {
    DayKey.range(from, to).compactMap { k in
        let wd = DayKey.calendar.component(.weekday, from: DayKey.date(k)!)
        guard (2...6).contains(wd), !closed.contains(k) else { return nil }
        return DailyBar(date: k, close: close, changePercent: nil)
    }
}

private func days(_ lots: [Lot]) -> [String] { lots.map { DayKey.key($0.date) } }

@Suite struct DCATests {
    // 2026-11-06, 13, 20, 27 and 12-04 are Fridays.

    @Test func weeklySchedule() {
        let p = DCAPlan(weekday: 6, size: 500, start: "2026-11-03")
        #expect(p.firstDay == "2026-11-06")
        #expect(p.processedThrough == "2026-11-02")
        #expect(p.scheduledDays(after: p.processedThrough, through: "2026-11-30")
                == ["2026-11-06", "2026-11-13", "2026-11-20", "2026-11-27"])
        #expect(p.scheduledDays(after: "2026-11-13", through: "2026-11-27") == ["2026-11-20", "2026-11-27"])
    }

    @Test func biweeklyScheduleAnchorsOnFirstDay() {
        let p = DCAPlan(weekday: 6, everyWeeks: 2, size: 500, start: "2026-11-06")
        #expect(p.scheduledDays(after: "2026-11-05", through: "2026-12-31")
                == ["2026-11-06", "2026-11-20", "2026-12-04", "2026-12-18"])
        // Jumping ahead keeps the same two-week rhythm.
        #expect(p.scheduledDays(after: "2026-11-21", through: "2026-12-10") == ["2026-12-04"])
    }

    @Test func endDateIsInclusive() {
        var p = DCAPlan(weekday: 6, size: 500, start: "2026-11-01", end: "2026-11-20")
        #expect(p.scheduledDays(after: p.processedThrough, through: "2026-12-31").last == "2026-11-20")
        #expect(!p.isFinished)
        p.processedThrough = "2026-11-20"
        #expect(p.nextDay == nil && p.isFinished)
    }

    @Test func buysAtCloseByAmountAndUnits() {
        let b = bars("2026-11-02", "2026-11-30", close: 2.5)
        let byAmount = DCAPlan(weekday: 6, size: 500, start: "2026-11-01").run(bars: b)
        #expect(days(byAmount.lots) == ["2026-11-06", "2026-11-13", "2026-11-20", "2026-11-27"])
        #expect(byAmount.lots.allSatisfy { $0.cost == 500 && $0.price == 2.5 && $0.quantity == 200 })
        #expect(byAmount.processedThrough == "2026-11-27")

        let plan = DCAPlan(weekday: 6, sizeKind: .quantity, size: 100, start: "2026-11-01")
        let byUnits = plan.run(bars: b)
        #expect(byUnits.lots.allSatisfy { $0.cost == 250 && abs($0.quantity - 100) < 1e-9 && $0.planID == plan.id })
    }

    private func runAmount(_ rounding: DCAPlan.Rounding, lot: Double = 100, size: Double = 500,
                           close: Double) -> (lots: [Lot], processedThrough: String) {
        DCAPlan(weekday: 6, size: size, rounding: rounding, lotSize: lot, start: "2026-11-01")
            .run(bars: bars("2026-11-02", "2026-11-30", close: close))
    }

    @Test func amountRoundsDownToWholeLots() {
        func run(_ close: Double, lot: Double = 100, size: Double = 500) -> [Lot] {
            runAmount(.down, lot: lot, size: size, close: close).lots
        }
        // ¥500 at 2.50 → exactly 200 shares.
        #expect(run(2.5).allSatisfy { abs($0.quantity - 200) < 1e-9 && abs($0.cost - 500) < 1e-9 })
        // ¥500 at 3.00 → 100 shares (200 would be ¥600), costing ¥300.
        #expect(run(3).allSatisfy { abs($0.quantity - 100) < 1e-9 && abs($0.cost - 300) < 1e-9 })
        // ¥1000 at 10.00 → exactly one lot.
        #expect(run(10, size: 1000).allSatisfy { abs($0.quantity - 100) < 1e-9 })
        // Lot of 200: ¥1000 at 2.00 → 400 shares; lot of 1: ¥500 at 3.00 → 166 shares.
        #expect(run(2, lot: 200, size: 1000).allSatisfy { abs($0.quantity - 400) < 1e-9 })
        #expect(run(3, lot: 1).allSatisfy { abs($0.quantity - 166) < 1e-9 && abs($0.cost - 498) < 1e-9 })
        // ¥500 at 6.00: one lot costs ¥600, so nothing is bought, but the days still count as handled.
        let none = runAmount(.down, close: 6)
        #expect(none.lots.isEmpty)
        #expect(none.processedThrough == "2026-11-27")
    }

    @Test func amountRoundsToNearestLotOrExact() {
        // ¥500 at 3.00 = 1.67 lots → 2 lots, ¥600 (over the amount).
        let near = runAmount(.nearest, close: 3).lots
        #expect(near.count == 4 && near.allSatisfy { abs($0.quantity - 200) < 1e-9 && abs($0.cost - 600) < 1e-9 })
        // ¥500 at 4.00 = 1.25 lots → 1 lot, ¥400.
        #expect(runAmount(.nearest, close: 4).lots.allSatisfy { abs($0.cost - 400) < 1e-9 })
        // ¥100 at 3.00 = 0.33 lots → nothing, days still handled.
        let none = runAmount(.nearest, size: 100, close: 3)
        #expect(none.lots.isEmpty && none.processedThrough == "2026-11-27")
        // Exact ignores the lot size.
        #expect(runAmount(.exact, close: 3).lots.allSatisfy { $0.cost == 500 })
        #expect(Market.sh.defaultLotSize == 100 && Market.fund.defaultLotSize == 1)
    }

    @Test func holidayBuysNextTradingDayOrSkips() {
        let b = bars("2026-11-02", "2026-11-30", closed: ["2026-11-13", "2026-11-16"])
        let next = DCAPlan(weekday: 6, size: 500, start: "2026-11-01").run(bars: b)
        #expect(days(next.lots) == ["2026-11-06", "2026-11-17", "2026-11-20", "2026-11-27"])

        let skip = DCAPlan(weekday: 6, size: 500, nonTradingDay: .skip, start: "2026-11-01").run(bars: b)
        #expect(days(skip.lots) == ["2026-11-06", "2026-11-20", "2026-11-27"])
        #expect(skip.processedThrough == "2026-11-27")
    }

    @Test func pendingDayWaitsForItsBar() {
        // Bars stop on Thursday 11-26 (e.g. today is Friday 11-27, or a fund NAV isn't out yet).
        let p = DCAPlan(weekday: 6, size: 500, start: "2026-11-01")
        let r = p.run(bars: bars("2026-11-02", "2026-11-26"))
        #expect(days(r.lots) == ["2026-11-06", "2026-11-13", "2026-11-20"])
        #expect(r.processedThrough == "2026-11-20")

        // A holiday Friday with no later bar yet also waits, rather than being skipped.
        let skip = DCAPlan(weekday: 6, size: 500, nonTradingDay: .skip, start: "2026-11-01")
        let r2 = skip.run(bars: bars("2026-11-02", "2026-11-13", closed: ["2026-11-13"]))
        #expect(r2.processedThrough == "2026-11-06")
        #expect(skip.run(bars: []).lots.isEmpty)
    }

    @MainActor @Test func storeAppliesRunOnceAndKeepsDeletions() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "plan-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PortfolioStore(fileURL: url)
        let hid = store.addHolding(code: "510300", market: .sh, lot: Lot(price: 4, cost: 1000))
        let plan = DCAPlan(weekday: 6, size: 500, start: "2026-11-01")
        store.addPlan(plan, to: hid)

        let b = bars("2026-11-02", "2026-11-20")
        let r = plan.run(bars: b)
        store.applyPlanRun(holdingID: hid, planID: plan.id, lots: r.lots, from: plan.processedThrough, to: r.processedThrough)
        // A second, stale run (same starting point) is ignored.
        store.applyPlanRun(holdingID: hid, planID: plan.id, lots: r.lots, from: plan.processedThrough, to: r.processedThrough)
        #expect(store.holdings[0].lots.count == 4)

        // Deleting a generated buy sticks: the next run starts after the handled days.
        let deleted = store.holdings[0].lots.first { $0.planID == plan.id }!
        store.removeLot(deleted.id, from: hid)
        let current = store.holdings[0].plans[0]
        let r2 = current.run(bars: bars("2026-11-02", "2026-11-27"))
        #expect(days(r2.lots) == ["2026-11-27"])

        // Editing keeps progress; deleting the plan can keep its buys as manual ones.
        var edited = current
        edited.size = 800
        edited.processedThrough = "2000-01-01"
        store.updatePlan(edited, in: hid)
        #expect(store.holdings[0].plans[0].processedThrough == "2026-11-20")
        #expect(store.holdings[0].plans[0].size == 800)
        store.removePlan(plan.id, from: hid, deleteLots: false)
        #expect(store.holdings[0].plans.isEmpty && store.holdings[0].lots.count == 3)
        #expect(store.holdings[0].lots.allSatisfy { $0.planID == nil })

        // Round-trips through disk.
        let reloaded = PortfolioStore(fileURL: url)
        #expect(reloaded.holdings == store.holdings)
    }

    @Test func decodesPortfolioFromBeforePlans() throws {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","code":"600519","market":"sh","name":"","lots":[{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","date":786000000,"costPerUnit":10,"amount":1000}]}]"#
        let h = try JSONDecoder().decode([Holding].self, from: Data(json.utf8))
        #expect(h[0].plans.isEmpty && h[0].lots[0].planID == nil)
    }

    @Test func lotKeepsOriginalJSONKeys() throws {
        let json = #"{"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","date":786000000,"costPerUnit":10,"amount":1000}"#
        let lot = try JSONDecoder().decode(Lot.self, from: Data(json.utf8))
        #expect(lot.price == 10 && lot.cost == 1000 && lot.quantity == 100)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(lot)) as? [String: Any]
        #expect(Set(encoded?.keys ?? [:].keys) == ["id", "date", "costPerUnit", "amount"])

        let plan = DCAPlan(sizeKind: .quantity, size: 100, start: "2026-11-01")
        let planJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as? [String: Any]
        #expect(planJSON?["sizeKind"] as? String == "units")
    }

    @Test func plansFromBeforeRoundingKeepOldRule() throws {
        func holding(_ market: String, plan extra: String = "") throws -> Holding {
            let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","code":"600519","market":"\#(market)","lots":[],"plans":[{"id":"8F9619FF-8B86-D011-B42D-00C04FC964FF","weekday":6,"everyWeeks":1,"sizeKind":"amount","size":500,"nonTradingDay":"nextTradingDay","start":"2026-11-01","isPaused":false,"processedThrough":"2026-10-31"\#(extra)}]}"#
            return try JSONDecoder().decode(Holding.self, from: Data(json.utf8))
        }
        let stock = try holding("sh").plans[0]
        #expect(stock.rounding == .down && stock.lotSize == 100)
        #expect(try holding("jj").plans[0].rounding == .exact)
        // Saved values win.
        let saved = try holding("sh", plan: #","rounding":"nearest","lotSize":200"#).plans[0]
        #expect(saved.rounding == .nearest && saved.lotSize == 200)
        let fundExact = try holding("sh", plan: #","rounding":"exact","lotSize":100"#).plans[0]
        #expect(fundExact.rounding == .exact)
        // Round-trips.
        let h = Holding(code: "600519", market: .sh, plans: [DCAPlan(size: 500, rounding: .nearest, lotSize: 200, start: "2026-11-01")])
        #expect(try JSONDecoder().decode(Holding.self, from: JSONEncoder().encode(h)) == h)
    }
}
