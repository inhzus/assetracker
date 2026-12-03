import SwiftUI
import Charts
import AssetrackerCore

/// Daily closing price since just before the first buy, with a marker at each buy's date and cost.
struct PriceChartView: View {
    @Environment(HistoryBook.self) private var history
    let holding: Holding
    let quote: Quote?
    /// Average cost per unit, drawn as a dashed reference line.
    var avgCost: Double? = nil

    // `@State` is a macro the Command Line Tools can't load; use an ObservableObject like MonthPnLView.
    @StateObject private var local = LocalState()

    private final class LocalState: ObservableObject {
        @Published var bars: [DailyBar] = []
        @Published var loaded = false
        @Published var selectedDate: Date?
    }

    private struct Point: Identifiable {
        var date: Date
        var price: Double
        var id: Date { date }
    }

    private struct Buy: Identifiable {
        var id: UUID
        var date: Date
        var cost: Double
        var units: Double
    }

    /// Earliest buy day, a few days earlier so the first buy has some line before it.
    private var startKey: String? {
        holding.lots.map(\.date).min().map { DayKey.adding(-5, to: DayKey.key($0)) }
    }

    private var points: [Point] {
        DailyPnL.series(local.bars, quote: quote).compactMap { b in
            DayKey.date(b.date).map { Point(date: $0, price: b.close) }
        }
    }

    private var buys: [Buy] {
        holding.lots.compactMap { lot in
            DayKey.date(DayKey.key(lot.date)).map {
                Buy(id: lot.id, date: $0, cost: lot.costPerUnit, units: lot.shares)
            }
        }
    }

    var body: some View {
        let points = self.points
        Group {
            if points.isEmpty {
                if !local.loaded || history.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Text("No price history").foregroundStyle(.secondary)
                }
            } else {
                chart(points)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .task(id: "\(holding.symbol)|\(startKey ?? "")") {
            local.loaded = false
            if let startKey {
                local.bars = await history.history(holding.symbol, from: startKey)
            } else {
                local.bars = []
            }
            local.loaded = true
        }
    }

    private func chart(_ points: [Point]) -> some View {
        let buys = self.buys
        let selected = local.selectedDate.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        return Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date, unit: .day), y: .value("Price", p.price))
                    .interpolationMethod(.linear)
                    .foregroundStyle(Color.accentColor)
            }
            ForEach(buys) { b in
                PointMark(x: .value("Date", b.date, unit: .day), y: .value("Price", b.cost))
                    .symbol(.triangle)
                    .symbolSize(60)
                    .foregroundStyle(Fmt.color(1))
            }
            if let avgCost {
                RuleMark(y: .value("Cost", avgCost))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text("Cost \(Fmt.num(avgCost, digits: holding.market == .fund ? 4 : 2))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        tooltip(selected, buys: buys.filter {
                            DayKey.calendar.isDate($0.date, inSameDayAs: selected.date)
                        })
                    }
            }
        }
        .chartYScale(domain: yDomain(points, buys))
        .chartXScale(domain: xDomain(points, buys))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: axisDateFormat, collisionResolution: .greedy)
            }
        }
        .chartXSelection(value: $local.selectedDate)
        .accessibilityIdentifier("priceChart")
    }

    private var axisDateFormat: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month(.defaultDigits).day()
        style.timeZone = DayKey.calendar.timeZone
        return style
    }

    /// Tight range around prices, buy costs and the cost line, with a little headroom.
    private func yDomain(_ points: [Point], _ buys: [Buy]) -> ClosedRange<Double> {
        let ys = points.map(\.price) + buys.map(\.cost) + (avgCost.map { [$0] } ?? [])
        let lo = ys.min() ?? 0, hi = ys.max() ?? 1
        let pad = max((hi - lo) * 0.08, hi * 0.005)
        return (lo - pad)...(hi + pad)
    }

    /// Covers the line and every buy, padded a day each side so edge markers aren't clipped.
    private func xDomain(_ points: [Point], _ buys: [Buy]) -> ClosedRange<Date> {
        let dates = points.map(\.date) + buys.map(\.date)
        let lo = dates.min() ?? .now, hi = dates.max() ?? .now
        return lo.addingTimeInterval(-86_400)...hi.addingTimeInterval(86_400)
    }

    private func tooltip(_ p: Point, buys: [Buy]) -> some View {
        var style = Date.FormatStyle.dateTime.year().month(.abbreviated).day()
        style.timeZone = DayKey.calendar.timeZone
        return VStack(alignment: .leading, spacing: 2) {
            Text(p.date.formatted(style)).font(.caption2).foregroundStyle(.secondary)
            Text(Fmt.num(p.price, digits: holding.market == .fund ? 4 : 2)).font(.caption.weight(.semibold))
            ForEach(buys) { b in
                Text("Buy \(Fmt.num(b.units)) @ \(Fmt.num(b.cost, digits: 4))")
                    .font(.caption2).foregroundStyle(Fmt.color(1))
            }
        }
        .monospacedDigit()
        .padding(6)
        .background(.regularMaterial, in: .rect(cornerRadius: 6))
    }
}
