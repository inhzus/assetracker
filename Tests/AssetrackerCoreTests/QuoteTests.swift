import Testing
import Foundation
@testable import AssetrackerCore

let fixture = """
v_sh600519="1~贵州茅台~600519~1481.78~1481.06~1470.58~39828~23412~16416~1481.78~29~1481.73~1~1481.70~1~1481.69~5~1481.66~2~1484.46~1~1484.49~1~1485.00~23~1485.01~6~1485.02~1~~20261202161448~0.72~0.05~1494.74~1462.00~1481.78/39828/5897556354~39828~589756~0.32~22.55~~1494.74~1462.00~2.21~18523.46~18523.46~6.83~1629.17~1332.95~0.97~6~1480.74~21.55~22.50~~~-0.07~589755.6354~237.0848~16~   A~GP-A~9.83~0.47~3.51~30.29~26.74~1539.98~1151.01~2.71~2.44~14.02~1250081601~1250081601~8.57~7.86~1250081601~~~7.06~-0.35~~CNY~0~___D__F__N~1485.50~-3~";
v_sz000001="51~平安银行~000001~12.11~12.16~12.11~1216819~562240~654579~12.11~1329~12.10~3300~12.09~4799~12.08~1802~12.07~1373~12.12~452~12.13~3739~12.14~2861~12.15~10063~12.16~6404~~20261202161500~-0.05~-0.41~12.16~12.04~12.11/1216819/1472524022~1216819~147252~0.63~5.40~~12.16~12.04~0.99~2350.03~2350.06~0.49~13.38~10.94~0.74~-10916~12.10~4.50~5.51~~~0.03~147252.4022~61.1555~505~   A~GP-A~12.12~-2.34~5.03~7.81~0.73~12.51~9.74~-0.74~3.15~3.76~19405684991~19405918198~-30.22~18.71~19405684991~~~9.78~-0.08~~CNY~0~~12.05~12499~";
v_jj110022="110022~易方达消费行业股票A~0.0000~0.0000~~2.9780~2.9780~-0.1341~2026-12-02~";
v_pv_none_match="1";
"""

@Suite struct QuoteTests {
    @Test func parsesStocksAndFunds() {
        let q = GtimgQuoteAPI.parse(fixture)
        #expect(q.count == 3)
        #expect(q["sh600519"] == Quote(symbol: "sh600519", name: "贵州茅台", price: 1481.78, changePercent: 0.0005, time: "20261202161448"))
        #expect(q["sz000001"]?.price == 12.11)
        #expect(abs(q["sz000001"]!.changePercent! - (-0.0041)) < 1e-12)
        let fund = q["jj110022"]
        #expect(fund?.name == "易方达消费行业股票A")
        #expect(fund?.price == 2.978)
        #expect(fund?.time == "2026-12-02")
        #expect(q["sh600519"]?.displayTime == "2026-12-02 16:14")
    }

    @Test func suspendedStockFallsBackToPrevClose() {
        var f = Array(repeating: "", count: 40)
        f[1] = "X"; f[3] = "0.00"; f[4] = "9.50"
        let q = GtimgQuoteAPI.parse("v_sz000002=\"\(f.joined(separator: "~"))\";")
        #expect(q["sz000002"]?.price == 9.5)
    }

    @Test func decodesGBK() {
        let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let data = "v_jj110022=\"110022~易方达~0~0~~2.9780~2.9780~0~2026-12-02~\";".data(using: String.Encoding(rawValue: enc))!
        #expect(GtimgQuoteAPI.parse(GtimgQuoteAPI.decode(data))["jj110022"]?.name == "易方达")
    }

    @MainActor @Test func refreshFillsNamesAndKeepsOldQuotesOnFailure() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "assetracker-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PortfolioStore(fileURL: url)
        store.addHolding(code: "600519", market: .sh, lot: Lot(costPerUnit: 1400, amount: 14000))
        store.addHolding(code: "999999", market: .sh, lot: Lot(costPerUnit: 1, amount: 1))

        let book = QuoteBook { _ in GtimgQuoteAPI.parse(fixture) }
        await book.refresh(store)
        #expect(store.holdings[0].name == "贵州茅台")
        #expect(book.price(for: store.holdings[0]) == 1481.78)
        #expect(book.lastError?.contains("SH999999") == true)

        let failing = QuoteBook { _ in throw URLError(.notConnectedToInternet) }
        await failing.refresh(store)
        #expect(failing.lastError != nil)
    }
}
