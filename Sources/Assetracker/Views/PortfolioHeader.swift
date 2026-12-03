import SwiftUI
import AssetrackerCore

/// Portfolio-wide totals shown above the holdings table.
struct PortfolioHeader: View {
    let total: PnL.Total

    var body: some View {
        // Three columns when there's room; otherwise one compact row per metric.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                Metric(title: "Market Value", value: Fmt.money(total.marketValue),
                       detail: "Cost basis \(Fmt.money(total.costBasis))")
                Divider()
                Metric(title: "Total P&L", value: Fmt.signed(total.pnl), valueColor: Fmt.color(total.pnl),
                       detail: Fmt.percent(total.pnlPercent), detailColor: Fmt.color(total.pnl))
                    .accessibilityIdentifier("totalPnL")
                Divider()
                Metric(title: "Day P&L", value: Fmt.signed(total.dayChange), valueColor: Fmt.color(total.dayChange),
                       detail: Fmt.percent(total.dayChangePercent), detailColor: Fmt.color(total.dayChange))
            }
            .fixedSize(horizontal: false, vertical: true)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                CompactRow(title: "Market Value", value: Fmt.money(total.marketValue), detail: nil, color: .primary)
                CompactRow(title: "Total P&L", value: Fmt.signed(total.pnl),
                           detail: Fmt.percent(total.pnlPercent), color: Fmt.color(total.pnl))
                CompactRow(title: "Day P&L", value: Fmt.signed(total.dayChange),
                           detail: Fmt.percent(total.dayChangePercent), color: Fmt.color(total.dayChange))
            }
            .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.quinary, in: .rect(cornerRadius: 12))
    }
}

private struct Metric: View {
    let title: String
    let value: String
    var valueColor: Color = .primary
    let detail: String
    var detailColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).foregroundStyle(valueColor)
            Text(detail).font(.callout).foregroundStyle(detailColor)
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
