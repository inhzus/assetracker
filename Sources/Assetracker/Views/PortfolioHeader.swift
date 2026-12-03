import SwiftUI
import AssetrackerCore

/// Funds whose latest NAV is older than the market's latest session, so their "day" change is from an earlier day.
struct StaleNAVs: Equatable {
    let count: Int
    /// The oldest NAV day among them (`yyyy-MM-dd`).
    let day: String

    /// Compares each fund's NAV day with the newest stock/ETF quote day. With no exchange-traded holdings there's
    /// nothing to compare against, so nothing is flagged.
    static func find(_ rows: [HoldingRow]) -> StaleNAVs? {
        guard let session = rows.filter({ $0.holding.market != .fund })
            .compactMap({ $0.quote.flatMap(Fmt.quoteDay) }).max() else { return nil }
        let stale = rows.filter { $0.holding.market == .fund }
            .compactMap { $0.quote.flatMap(Fmt.quoteDay) }
            .filter { $0 < session }
        guard let oldest = stale.min() else { return nil }
        return StaleNAVs(count: stale.count, day: oldest)
    }

    var caption: String { "\(count) fund\(count == 1 ? "" : "s") awaiting today's NAV" }
    var help: String {
        "Off-exchange funds publish their NAV in the evening. Until then, Day P&L uses each fund's latest NAV change "
            + "(as old as \(Fmt.dayTitle(day))), so it can differ from today's cell in the calendar."
    }
}

/// Portfolio-wide totals shown above the holdings table.
struct PortfolioHeader: View {
    let total: PnL.Total
    var staleNAVs: StaleNAVs? = nil

    var body: some View {
        // Three columns when there's room; otherwise one compact row per metric.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                Metric(title: "Market Value", value: Fmt.money(total.marketValue),
                       caption: "Cost basis \(Fmt.money(total.costBasis))")
                Divider()
                Metric(title: "Total P&L", value: Fmt.signed(total.pnl), valueColor: Fmt.color(total.pnl),
                       detail: Fmt.percent(total.pnlPercent))
                    .accessibilityIdentifier("totalPnL")
                Divider()
                Metric(title: "Day P&L", value: Fmt.signed(total.dayChange), valueColor: Fmt.color(total.dayChange),
                       detail: Fmt.percent(total.dayChangePercent), caption: staleNAVs?.caption)
                    .help(staleNAVs?.help ?? "")
            }
            .fixedSize(horizontal: false, vertical: true)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                CompactRow(title: "Market Value", value: Fmt.money(total.marketValue), detail: nil, color: .primary)
                CompactRow(title: "Total P&L", value: Fmt.signed(total.pnl),
                           detail: Fmt.percent(total.pnlPercent), color: Fmt.color(total.pnl))
                CompactRow(title: "Day P&L", value: Fmt.signed(total.dayChange),
                           detail: Fmt.percent(total.dayChangePercent), color: Fmt.color(total.dayChange))
                    .help(staleNAVs?.help ?? "")
            }
            .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.quinary, in: .rect(cornerRadius: 12))
    }
}

/// Title, a big value with its percentage beside it, and an optional gray caption underneath.
private struct Metric: View {
    let title: String
    let value: String
    var valueColor: Color = .primary
    var detail: String? = nil
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.title2.weight(.semibold))
                if let detail { Text(detail).font(.callout.weight(.medium)) }
            }
            .foregroundStyle(valueColor)
            // Always reserve the caption line so the three columns keep the same height.
            Text(caption ?? " ").font(.caption).foregroundStyle(.secondary)
                .accessibilityHidden(caption == nil)
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CompactRow: View {
    let title: String
    let value: String
    let detail: String?
    let color: Color

    var body: some View {
        GridRow {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.headline).foregroundStyle(color)
                .gridColumnAlignment(.trailing)
            Text(detail ?? "").font(.callout).foregroundStyle(color)
                .gridColumnAlignment(.trailing)
        }
        .lineLimit(1)
    }
}
