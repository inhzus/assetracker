import SwiftUI
import AssetrackerCore

/// Funds whose latest NAV is older than the market's latest session, so their "day" change is from an earlier day.
struct StaleNAVs: Equatable {
    let count: Int
    /// The oldest NAV day among them (`yyyy-MM-dd`).
    let day: String
    /// The newest NAV day among them: the last session before today, shown as "yesterday".
    let previous: String

    /// Compares each fund's NAV day with the newest stock/ETF quote day. With no exchange-traded holdings there's
    /// nothing to compare against, so nothing is flagged.
    static func find(_ rows: [HoldingRow]) -> StaleNAVs? {
        guard let session = rows.filter({ $0.holding.market != .fund })
            .compactMap({ $0.quote.flatMap(Fmt.quoteDay) }).max() else { return nil }
        let stale = rows.filter { $0.holding.market == .fund }
            .compactMap { $0.quote.flatMap(Fmt.quoteDay) }
            .filter { $0 < session }
        guard let oldest = stale.min(), let newest = stale.max() else { return nil }
        return StaleNAVs(count: stale.count, day: oldest, previous: newest)
    }

    var caption: String { "\(count) fund\(count == 1 ? "" : "s") awaiting today's NAV" }
    var help: String {
        "\(caption). Off-exchange funds publish their NAV in the evening. Until then, Day P&L uses each fund's "
            + "latest NAV change (as old as \(Fmt.dayTitle(day))), so it can differ from today's cell in the calendar. "
            + "The line below is \(Fmt.dayTitle(previous))'s P&L, as in the calendar."
    }
}

/// The trading day the header's Day P&L is for: the newest quote day across all holdings.
func sessionDay(_ rows: [HoldingRow]) -> String? {
    rows.compactMap { $0.quote.flatMap(Fmt.quoteDay) }.max()
}

/// A finished day's portfolio P&L, shown while today's is still missing fund NAVs.
struct PreviousDay: Equatable {
    let day: String
    let entry: DailyPnL.Entry
}

/// Portfolio-wide totals shown above the holdings table.
struct PortfolioHeader: View {
    let total: PnL.Total
    var sessionDay: String? = nil
    var staleNAVs: StaleNAVs? = nil
    var previousDay: PreviousDay? = nil
    @AppStorage(SettingsKey.hideAmounts) private var hide = false

    private var dayTitle: String { sessionDay.map { "Day P&L · \(Fmt.dayTitle($0))" } ?? "Day P&L" }
    /// The previous day's figure, only while today's is incomplete.
    private var shownPrevious: PreviousDay? {
        guard let staleNAVs, let previousDay, previousDay.day == staleNAVs.previous else { return nil }
        return previousDay
    }
    private var dayCaption: Text? {
        if let prev = shownPrevious {
            // Blur can't apply to part of a Text, so while hidden the amount is left out and only the % shows.
            let pnl = hide ? "" : "\(Fmt.signed(prev.entry.pnl))  "
            let amount = Text("\(pnl)\(Fmt.percent(prev.entry.percent))")
                .foregroundStyle(Fmt.color(prev.entry.pnl))
            return Text("\(Fmt.dayTitle(prev.day))  \(amount)")
        }
        return staleNAVs.map { Text($0.caption) }
    }

    var body: some View {
        // Three columns when there's room; otherwise one compact row per metric.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                Metric(title: "Market Value", value: Fmt.money(total.marketValue),
                       caption: Text("Cost basis"), captionAmount: Fmt.money(total.costBasis))
                Divider()
                Metric(title: "Total P&L", value: Fmt.signed(total.pnl), valueColor: Fmt.color(total.pnl),
                       detail: Fmt.percent(total.pnlPercent))
                    .accessibilityIdentifier("totalPnL")
                Divider()
                Metric(title: dayTitle, titleSymbol: staleNAVs == nil ? nil : "hourglass",
                       value: Fmt.signed(total.dayChange), valueColor: Fmt.color(total.dayChange),
                       detail: Fmt.percent(total.dayChangePercent), caption: dayCaption)
                    .help(staleNAVs?.help ?? "")
                    .accessibilityIdentifier("dayPnL")
            }
            .fixedSize(horizontal: false, vertical: true)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                CompactRow(title: "Market Value", value: Fmt.money(total.marketValue), detail: nil, color: .primary)
                CompactRow(title: "Total P&L", value: Fmt.signed(total.pnl),
                           detail: Fmt.percent(total.pnlPercent), color: Fmt.color(total.pnl))
                CompactRow(title: dayTitle, value: Fmt.signed(total.dayChange),
                           detail: Fmt.percent(total.dayChangePercent), color: Fmt.color(total.dayChange))
                    .help(staleNAVs?.help ?? "")
                if let prev = shownPrevious {
                    CompactRow(title: Fmt.dayTitle(prev.day), value: Fmt.signed(prev.entry.pnl),
                               detail: Fmt.percent(prev.entry.percent), color: Fmt.color(prev.entry.pnl))
                        .help(staleNAVs?.help ?? "")
                }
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
    /// An SF Symbol after the title, e.g. to flag an incomplete figure.
    var titleSymbol: String? = nil
    let value: String
    var valueColor: Color = .primary
    var detail: String? = nil
    var caption: Text? = nil
    /// An amount after the caption, blurred while amounts are hidden (the value always is).
    var captionAmount: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                if let titleSymbol { Image(systemName: titleSymbol).imageScale(.small) }
            }
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.title2.weight(.semibold)).sensitive()
                if let detail { Text(detail).font(.callout.weight(.medium)) }
            }
            .foregroundStyle(valueColor)
            // Always reserve the caption line so the three columns keep the same height.
            HStack(spacing: 4) {
                caption ?? Text(" ")
                if let captionAmount { Text(captionAmount).sensitive() }
            }
            .font(.caption).foregroundStyle(.secondary)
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
                .sensitive()
                .gridColumnAlignment(.trailing)
            Text(detail ?? "").font(.callout).foregroundStyle(color)
                .gridColumnAlignment(.trailing)
        }
        .lineLimit(1)
    }
}
