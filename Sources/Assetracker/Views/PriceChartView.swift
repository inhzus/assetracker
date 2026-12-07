import SwiftUI
import Charts
import AssetrackerCore

/// Time span shown by `PriceChartView`. `all` starts just before the first purchase.
enum ChartRange: String, CaseIterable, Identifiable {
    case m1 = "1M", m3 = "3M", m6 = "6M", y1 = "1Y", y3 = "3Y", all = "All"
    var id: String { rawValue }

    /// Calendar days back from today, or nil for `all`.
    var days: Int? {
        switch self {
        case .m1: 30
        case .m3: 91
        case .m6: 182
        case .y1: 365
        case .y3: 1095
        case .all: nil
        }
    }

    var title: String {
        switch self {
        case .m1: "Last month"
        case .m3: "Last 3 months"
        case .m6: "Last 6 months"
        case .y1: "Last year"
        case .y3: "Last 3 years"
        case .all: "Since first purchase"
        }
    }
}

/// Daily closing price over the chosen range (by default since just before the first purchase), with a marker at each purchase's date and price.
struct PriceChartView: View {
    @Environment(HistoryBook.self) private var history
    let holding: Holding
    let quote: Quote?
    var range: ChartRange = .all
    /// Average cost per share / unit, drawn as a dashed reference line.
    var avgCost: Double? = nil

    // `@State` is a macro the Command Line Tools can't load; use an ObservableObject like MonthPnLView.
    @StateObject private var local = LocalState()

    private final class LocalState: ObservableObject {
        @Published var bars: [DailyBar] = []
        @Published var loaded = false
        /// Symbol `bars` belong to, so a newly selected holding never shows the previous one's line.
        @Published var symbol = ""
        @Published var selectedDate: Date?
    }

    private struct Point: Identifiable {
        var date: Date
        var price: Double
        var id: Date { date }
    }

    private struct Purchase: Identifiable {
        var id: UUID
        var date: Date
        var price: Double
        var quantity: Double
    }

    /// Earliest purchase day, a few days earlier so the first purchase has some line before it.
    private var firstPurchaseKey: String? {
        holding.lots.map(\.day).min().map { DayKey.adding(-5, to: $0) }
    }

    /// First day to show: a fixed span back from today, or just before the first purchase for `all`.
    private var startKey: String? {
        guard let days = range.days else { return firstPurchaseKey }
        return DayKey.adding(-days, to: DayKey.key(.now))
    }

    private var startDate: Date? { startKey.flatMap(DayKey.date) }

    private var points: [Point] {
        let start = startKey ?? ""
        return DailyPnL.series(local.bars.filter { $0.date >= start }, quote: quote).compactMap { b in
            DayKey.date(b.date).map { Point(date: $0, price: b.close) }
        }
    }

    private var purchases: [Purchase] {
        let start = startKey ?? ""
        return holding.lots.filter { $0.day >= start }.compactMap { lot in
            DayKey.date(lot.day).map {
                Purchase(id: lot.id, date: $0, price: lot.price, quantity: lot.quantity)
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
                VStack(alignment: .leading, spacing: 6) {
                    legend
                    chart(points)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .task(id: "\(holding.symbol)|\(startKey ?? "")") {
            if local.symbol != holding.symbol {
                local.bars = []
                local.loaded = false
            }
            // Old bars stay on screen while the new range loads; the spinner only shows when empty.
            if let startKey {
                local.bars = await history.history(holding.symbol, from: startKey)
            } else {
                local.bars = []
            }
            local.symbol = holding.symbol
            local.loaded = true
        }
    }

    private func chart(_ points: [Point]) -> some View {
        let purchases = self.purchases
        let selected = local.selectedDate.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        return Chart {
            ForEach(points) { p in
                LineMark(x: .value("Date", p.date, unit: .day), y: .value("Price", p.price))
                    .interpolationMethod(.linear)
                    .foregroundStyle(Color.accentColor)
            }
            ForEach(purchases) { b in
                PointMark(x: .value("Date", b.date, unit: .day), y: .value("Price", b.price))
                    .symbol(.triangle)
                    .symbolSize(60)
                    .foregroundStyle(Fmt.color(1))
            }
            if let avgCost {
                RuleMark(y: .value("Avg Cost", avgCost))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        tooltip(selected, purchases: purchases.filter {
                            DayKey.calendar.isDate($0.date, inSameDayAs: selected.date)
                        })
                    }
            }
        }
        .chartYScale(domain: yDomain(points, purchases))
        .chartXScale(domain: xDomain(points, purchases))
        .chartXAxis {
            // Spans longer than ~5 months label months with their year ("Feb '26"), so a 1Y chart isn't ambiguous.
            let domain = xDomain(points, purchases)
            let long = domain.upperBound.timeIntervalSince(domain.lowerBound) > 150 * 86_400
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisGridLine()
                if long {
                    AxisValueLabel(format: Fmt.axisMonth, collisionResolution: .greedy)
                } else {
                    AxisValueLabel(format: Fmt.axisDay, collisionResolution: .greedy)
                }
            }
        }
        .chartXSelection(value: $local.selectedDate)
        .accessibilityIdentifier("priceChart")
    }

    /// Labels live outside the plot so they never sit on top of the line or the purchase markers.
    private var legend: some View {
        HStack(spacing: 12) {
            if let avgCost {
                HStack(spacing: 4) {
                    HLine().stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(width: 14, height: 1)
                    Text("Avg cost \(Fmt.num(avgCost, digits: digits))")
                }
            }
            if !purchases.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "triangle.fill").font(.system(size: 7)).foregroundStyle(Fmt.color(1))
                    Text("Purchase")
                }
            }
            Spacer()
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private var digits: Int { holding.market == .fund ? 4 : 2 }

    /// Tight range around prices, purchase prices and the avg cost line, with a little headroom.
    private func yDomain(_ points: [Point], _ purchases: [Purchase]) -> ClosedRange<Double> {
        let ys = points.map(\.price) + purchases.map(\.price) + (avgCost.map { [$0] } ?? [])
        let lo = ys.min() ?? 0, hi = ys.max() ?? 1
        let pad = max((hi - lo) * 0.08, hi * 0.005)
        return (lo - pad)...(hi + pad)
    }

    /// Covers the line and every purchase, padded a day each side so edge markers aren't clipped.
    private func xDomain(_ points: [Point], _ purchases: [Purchase]) -> ClosedRange<Date> {
        let dates = points.map(\.date) + purchases.map(\.date) + (range == .all ? [] : startDate.map { [$0] } ?? [])
        let lo = dates.min() ?? .now, hi = dates.max() ?? .now
        return lo.addingTimeInterval(-86_400)...hi.addingTimeInterval(86_400)
    }

    private func tooltip(_ p: Point, purchases: [Purchase]) -> some View {
        return VStack(alignment: .leading, spacing: 2) {
            Text(Fmt.date(p.date)).font(.caption2).foregroundStyle(.secondary)
            Text(Fmt.num(p.price, digits: digits)).font(.caption.weight(.semibold))
            ForEach(purchases) { b in
                HStack(spacing: 3) {
                    Text("Bought")
                    Text(Fmt.num(b.quantity)).sensitive()
                    Text("@ \(Fmt.num(b.price, digits: digits))")
                }
                .font(.caption2).foregroundStyle(Fmt.color(1))
            }
        }
        .monospacedDigit()
        .padding(6)
        .background(.regularMaterial, in: .rect(cornerRadius: 6))
    }
}

/// A horizontal line through the middle of its frame (for the dashed legend swatch).
private struct HLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
