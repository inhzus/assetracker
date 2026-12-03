import Testing
import Foundation
@testable import AssetrackerCore

private func tempURL() -> URL { FileManager.default.temporaryDirectory.appending(path: "portfolio-\(UUID()).json") }

private func weekdayBars(_ from: String, _ to: String, closed: Set<String> = []) -> [DailyBar] {
    DayKey.range(from, to).compactMap { k in
        let wd = DayKey.calendar.component(.weekday, from: DayKey.date(k)!)
        guard (2...6).contains(wd), !closed.contains(k) else { return nil }
        return DailyBar(date: k, close: 10, changePercent: nil)
    }
}

@Suite struct PortfolioFormatTests {
    @MainActor @Test func savesVersionedPortableJSON() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PortfolioStore(fileURL: url)
        let hid = store.addHolding(code: "600519", market: .sh, lot: Lot(day: "2026-11-20", price: 1400.5, cost: 14005))
        store.addPlan(DCAPlan(sizeKind: .quantity, size: 100, start: "2026-11-01"), to: hid)

        let root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(root["version"] as? Int == 2)
        let holdings = try #require(root["holdings"] as? [[String: Any]])
        let lot = try #require((holdings[0]["lots"] as? [[String: Any]])?.first)
        #expect(Set(lot.keys) == ["id", "day", "price", "cost"])
        #expect(lot["day"] as? String == "2026-11-20")
        #expect((holdings[0]["plans"] as? [[String: Any]])?.first?["sizeKind"] as? String == "units")

        #expect(PortfolioStore(fileURL: url).holdings == store.holdings)
    }

    @MainActor @Test func refusesOtherVersionsWithoutOverwriting() throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let v1 = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","code":"600519","market":"sh","lots":[]}]"#
        try Data(v1.utf8).write(to: url)

        let store = PortfolioStore(fileURL: url)
        #expect(store.holdings.isEmpty)
        #expect(store.lastError?.contains("unsupported format version") == true)
        store.addHolding(code: "000001", market: .sz, lot: Lot(price: 1, cost: 1))
        #expect(try String(contentsOf: url, encoding: .utf8) == v1)
    }

    @Test func costIsRoundedToTheFen() {
        #expect(Lot(price: 0.954, cost: 32722.199999999997).cost == 32722.2)
        #expect(Lot(price: 3.33, cost: 100.0049).cost == 100)
    }

    @Test func uuidV5MatchesRFCVector() {
        let dns = UUID(uuidString: "6BA7B810-9DAD-11D1-80B4-00C04FD430C8")!
        #expect(UUID.v5(namespace: dns, name: "python.org") == UUID(uuidString: "886313E1-3B8A-5372-9B90-0C9AEE199E5D"))
    }

    @Test func dcaLotIDsAreDeterministic() {
        let plan = DCAPlan(weekday: 6, size: 500, start: "2026-11-01")
        let bars = weekdayBars("2026-11-02", "2026-11-27")
        let a = plan.run(bars: bars).lots, b = plan.run(bars: bars).lots
        #expect(a.count == 4 && a.map(\.id) == b.map(\.id))
        #expect(Set(a.map(\.id)).count == 4)
        #expect(a[0].id == plan.lotID(for: "2026-11-06"))

        // Two scheduled days that land on the same bar (a long closure) still get distinct ids.
        let closed = Set(DayKey.range("2026-11-05", "2026-11-17"))
        let merged = plan.run(bars: weekdayBars("2026-11-02", "2026-11-20", closed: closed)).lots
        #expect(merged.map(\.day) == ["2026-11-18", "2026-11-18", "2026-11-20"])
        #expect(Set(merged.map(\.id)).count == 3)
    }
}
