import Testing
import Foundation
@testable import AssetrackerCore

private let rawKline = #"{"code":0,"msg":"","data":{"sh600519":{"day":[["2026-11-28","1.0","100.000","1","1","1"],["2026-12-01","1.0","110.000","1","1","1"],["2026-12-02","1.0","99.000","1","1","1"]],"qt":{}}}}"#
// Ex-dividend on 12-02: 1 yuan dividend, so adjusted prior closes are lower.
private let qfqKline = #"{"code":0,"msg":"","data":{"sh600519":{"qfqday":[["2026-11-28","1.0","99.000","1","1","1"],["2026-12-01","1.0","109.000","1","1","1"],["2026-12-02","1.0","99.000","1","1","1",{"nd":"2026"}]]}}}"#
private let lsjz = #"{"Data":{"LSJZList":[{"FSRQ":"2026-12-02","DWJZ":"2.9780","LJJZ":"2.9780","JZZZL":"-0.13"},{"FSRQ":"2026-12-01","DWJZ":"2.9820","LJJZ":"2.9820","JZZZL":""}]},"ErrCode":0,"TotalCount":61,"PageSize":20}"#

@Suite struct HistoryParsingTests {
    @Test func dayKeys() {
        #expect(DayKey.monthStart("2026-12-03") == "2026-12-01")
        #expect(DayKey.monthEnd("2026-12-03") == "2026-12-31")
        #expect(DayKey.monthEnd("2028-02-10") == "2028-02-29")
        #expect(DayKey.adding(1, to: "2026-12-31") == "2027-01-01")
        #expect(DayKey.range("2026-11-29", "2026-12-02").count == 4)
        #expect(DayKey.fromQuoteTime("20261202161448") == "2026-12-02")
        #expect(DayKey.fromQuoteTime("2026-12-02") == "2026-12-02")
        #expect(DayKey.fromQuoteTime("") == nil)
        // 23:30 UTC on Dec 2 is already Dec 3 in China.
        #expect(DayKey.key(ISO8601DateFormatter().date(from: "2026-12-02T23:30:00Z")!) == "2026-12-03")
    }

    @Test func mergesRawClosesWithAdjustedChange() {
        let raw = GtimgKlineAPI.parseCloses(Data(rawKline.utf8), symbol: "sh600519")!
        let adj = GtimgKlineAPI.parseCloses(Data(qfqKline.utf8), symbol: "sh600519")!
        #expect(raw.count == 3 && adj.count == 3)
        let bars = GtimgKlineAPI.merge(raw: raw, adjusted: adj)
        #expect(bars.map(\.close) == [100, 110, 99])
        #expect(bars[0].changePercent == nil)
        #expect(abs(bars[1].changePercent! - (109.0 / 99 - 1)) < 1e-12)
        #expect(abs(bars[2].changePercent! - (99.0 / 109 - 1)) < 1e-12)
    }

    @Test func parsesFundNav() {
        let (bars, total) = EastmoneyNavAPI.parse(Data(lsjz.utf8))!
        #expect(total == 61)
        #expect(bars == [DailyBar(date: "2026-12-01", close: 2.982, changePercent: nil),
                         DailyBar(date: "2026-12-02", close: 2.978, changePercent: -0.0013)])
    }

    @Test func fallsBackToRawChangeWithoutAdjustedCloses() {
        let raw = GtimgKlineAPI.parseCloses(Data(rawKline.utf8), symbol: "sh600519")!
        let bars = GtimgKlineAPI.merge(raw: raw, adjusted: [])
        #expect(bars[0].changePercent == nil)
        #expect(abs(bars[1].changePercent! - 0.1) < 1e-12)
    }

    @Test func blockPagesAreNotEmptyHistory() {
        let waf = Data(#"<!DOCTYPE html><html><head><script>window.location.href="https://waf.tencent.com/501page.html"</script></head></html>"#.utf8)
        #expect(GtimgKlineAPI.parseCloses(waf, symbol: "sh600519") == nil)
        #expect(GtimgKlineAPI.parseCloses(Data(rawKline.utf8), symbol: "sz000001") == nil)
        #expect(EastmoneyNavAPI.parse(waf) == nil)
        let empty = #"{"code":0,"msg":"","data":{"sh600519":{"day":[]}}}"#
        #expect(GtimgKlineAPI.parseCloses(Data(empty.utf8), symbol: "sh600519")?.isEmpty == true)
    }
}

@MainActor @Suite struct HistoryBookTests {
    typealias Call = [String] // [symbol, from, to]

    /// Returns one bar per weekday in the requested range, including today (which must not be stored).
    static func fakeFetcher(_ log: CallLog<Call>) -> HistoryBook.Fetcher {
        { symbol, from, to in
            log.append([symbol, from, to])
            return DayKey.range(from, to).compactMap { k in
                let wd = DayKey.calendar.component(.weekday, from: DayKey.date(k)!)
                return (wd == 1 || wd == 7) ? nil : DailyBar(date: k, close: 10, changePercent: 0.01)
            }
        }
    }

    @Test func fetchesOnceAndOnlyGaps() async {
        let clock = FakeClock("2026-12-03 10:00") // Thursday
        let log = CallLog<Call>()
        let cache = MarketCache(url: nil)
        let book = HistoryBook(cache: cache, fetcher: Self.fakeFetcher(log), now: { clock.now })

        await book.ensure(["sh600519"], from: "2026-12-01")
        #expect(log.all == [["sh600519", "2026-11-16", "2026-12-02"]])
        #expect(book.bars["sh600519"]?.last?.date == "2026-12-02")
        #expect(cache.bars("sh600519", from: "2026-12-03", to: "2026-12-03").isEmpty, "today is never stored")

        // Same day, later: everything is cached.
        clock.advance(3600)
        await book.ensure(["sh600519"], from: "2026-12-01")
        #expect(log.all.count == 1)

        // Next day: only the new day is fetched.
        clock.advance(86400)
        await book.ensure(["sh600519"], from: "2026-12-01")
        #expect(log.all.last == ["sh600519", "2026-12-03", "2026-12-03"])

        // An earlier window only fetches the missing head.
        await book.ensure(["sh600519"], from: "2026-11-20")
        #expect(log.all.last == ["sh600519", "2026-11-05", "2026-11-15"])
        #expect(book.bars["sh600519"]?.first?.date == "2026-11-05")
    }

    @Test func lateFundNavIsRetriedButThrottled() async {
        let clock = FakeClock("2026-12-03 10:00")
        let log = CallLog<Call>()
        let cache = MarketCache(url: nil)
        // NAV for 12-02 isn't out yet.
        let fetcher: HistoryBook.Fetcher = { s, f, t in
            log.append([s, f, t])
            return [DailyBar(date: "2026-12-01", close: 1, changePercent: 0)].filter { $0.date >= f && $0.date <= t }
        }
        let book = HistoryBook(cache: cache, fetcher: fetcher, now: { clock.now })
        await book.ensure(["jj110022"], from: "2026-12-01")
        #expect(cache.coverage("jj110022")?.to == "2026-12-01")

        clock.advance(60)
        await book.ensure(["jj110022"], from: "2026-12-01")
        #expect(log.all.count == 1, "throttled")

        clock.advance(300)
        await book.ensure(["jj110022"], from: "2026-12-01")
        #expect(log.all.last == ["jj110022", "2026-12-02", "2026-12-02"])
    }

    @Test func failureLeavesCoverageUntouched() async {
        let clock = FakeClock("2026-12-03 10:00")
        let cache = MarketCache(url: nil)
        let book = HistoryBook(cache: cache, fetcher: { _, _, _ in throw URLError(.timedOut) }, now: { clock.now })
        await book.ensure(["sh600519"], from: "2026-12-01")
        #expect(book.lastError?.contains("SH600519") == true)
        #expect(cache.coverage("sh600519") == nil)
    }

    @Test func historyLoadsWindowWithoutReplacingBars() async {
        let clock = FakeClock("2026-12-03 10:00")
        let log = CallLog<Call>()
        let cache = MarketCache(url: nil)
        let book = HistoryBook(cache: cache, fetcher: Self.fakeFetcher(log), now: { clock.now })
        await book.ensure(["sh600519"], from: "2026-12-01")
        let windowed = book.bars["sh600519"]

        let full = await book.history("sh600519", from: "2026-10-01")
        #expect(full.first?.date == "2026-10-01")
        #expect(full.last?.date == "2026-12-02")
        #expect(book.bars["sh600519"] == windowed)
        #expect(log.all.last == ["sh600519", "2026-10-01", "2026-11-15"])
    }
}
