import SwiftUI
import AssetrackerCore

/// Details panel content for one holding: quote, position summary, price chart and its purchases.
/// Everything scrolls together, with the position numbers above the chart so they're visible without scrolling.
struct HoldingDetailView: View {
    @Environment(PortfolioStore.self) private var store
    let row: HoldingRow
    /// Portfolio market value, for the weight stat.
    let totalValue: Double
    let actions: HoldingActions
    let onEditLot: (Lot) -> Void
    let onEditPlan: (DCAPlan) -> Void

    @AppStorage("priceChartRange") private var range: ChartRange = .all
    @StateObject private var local = LocalState()
    private final class LocalState: ObservableObject {
        @Published var pendingDelete: Lot?
        @Published var pendingPlanDelete: DCAPlan?
    }

    private var holding: Holding { row.holding }
    private func onAddLot() { actions.addLot(holding.id) }
    private func onAddPlan() { actions.addPlan(holding.id) }
    private var isFund: Bool { holding.market == .fund }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                stats
                chart
                plans
                purchases
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            "Delete this purchase?",
            isPresented: Binding(get: { local.pendingDelete != nil }, set: { if !$0 { local.pendingDelete = nil } }),
            presenting: local.pendingDelete
        ) { lot in
            Button("Delete", role: .destructive) { store.removeLot(lot.id, from: holding.id) }
        } message: { lot in
            Text("\(Fmt.day(lot.day)) · \(Fmt.money(lot.cost)). This can't be undone.")
        }
        .confirmationDialog(
            "Delete this DCA plan?",
            isPresented: Binding(get: { local.pendingPlanDelete != nil }, set: { if !$0 { local.pendingPlanDelete = nil } }),
            presenting: local.pendingPlanDelete
        ) { plan in
            Button("Delete Plan, Keep Its Purchases") { store.removePlan(plan.id, from: holding.id, deleteLots: false) }
            Button("Delete Plan and Its Purchases", role: .destructive) {
                store.removePlan(plan.id, from: holding.id, deleteLots: true)
            }
        } message: { plan in
            let n = holding.lots.filter { $0.planID == plan.id }.count
            Text("\(plan.summary(isFund: isFund)). It has added \(n) purchase\(n == 1 ? "" : "s"). Kept purchases become manual purchases.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(row.name).font(.title2.bold()).lineLimit(2)
                HStack(spacing: 6) {
                    Text(holding.code)
                        .font(.caption.monospaced().weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                    Text(holding.market.displayName).font(.caption).foregroundStyle(.secondary)
                    // Here rather than at the panel's far edge, where it crowded the scroll bar.
                    Menu {
                        HoldingMenuItems(id: holding.id, actions: actions)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 16)
                            .background(.quaternary, in: Capsule())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More actions")
                    .accessibilityLabel("More")
                    .accessibilityIdentifier("holdingMore")
                }
                if let q = row.quote {
                    Text(Fmt.quoteTime(q, isFund: isFund))
                        .font(.caption).foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .help(holding.market == .fund ? "NAV date" : "Quote time")
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.num(row.pnl.price, digits: row.priceDigits))
                    .font(.largeTitle.weight(.semibold)).monospacedDigit()
                    .lineLimit(1)
                ChangePill(value: row.quote?.changePercent)
            }
        }
    }

    private var stats: some View {
        let p = row.pnl
        let pnl = Stat(title: "P&L", value: Fmt.signed(p.pnl), detail: Fmt.percent(p.pnlPercent),
                       color: Fmt.color(p.pnl), prominent: true, sensitive: true)
            .accessibilityIdentifier("holdingPnL")
        let today = Stat(title: "Day P&L", value: Fmt.signed(p.dayChange), detail: Fmt.percent(row.quote?.changePercent),
                         color: Fmt.color(p.dayChange), prominent: true, sensitive: true)
        let value = Stat(title: "Market value", value: Fmt.money(p.marketValue), prominent: true, sensitive: true)
        let costBasis = Stat(title: "Cost basis", value: Fmt.money(p.costBasis), sensitive: true)
        let weight = Stat(title: "Weight", value: totalValue > 0 ? p.marketValue.map { Fmt.share($0 / totalValue) } ?? "—" : "—")
        let quantity = Stat(title: holding.market.quantityTitle, value: Fmt.num(p.quantity), sensitive: true)
        let avg = Stat(title: "Avg cost", value: Fmt.num(p.avgCost, digits: row.priceDigits))
        return ViewThatFits(in: .horizontal) {
            // Wide: prominent numbers on the left, the secondary ones as a 2×2 grid on the right.
            HStack(alignment: .center, spacing: 16) {
                HStack(alignment: .top, spacing: 16) { pnl; today; value }
                    .frame(minWidth: 480)
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow { costBasis; weight }
                    GridRow { quantity; avg }
                }
                .frame(minWidth: 260)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 16) { pnl; today; value }
                Divider()
                HStack(alignment: .top, spacing: 12) { costBasis; weight; quantity; avg }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: .rect(cornerRadius: 12))
    }

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(range.title)
                Spacer()
                Picker("Range", selection: $range) {
                    ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .help("Chart time range")
                .accessibilityIdentifier("chartRange")
            }
            PriceChartView(holding: holding, quote: row.quote, range: range,
                           avgCost: row.pnl.quantity > 0 ? row.pnl.avgCost : nil)
                .padding(12)
                .background(.quinary, in: .rect(cornerRadius: 12))
        }
    }

    private var purchases: some View {
        let lots = holding.lots.sorted { $0.day > $1.day }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle("Purchases (\(lots.count))")
                Spacer()
                Button(action: onAddLot) { Label("New Purchase", systemImage: "plus") }
                    .controlSize(.small)
                    .help("Record a purchase of this holding")
                    .accessibilityIdentifier("addLot")
            }
            if lots.isEmpty {
                Text("No purchases yet.").font(.caption).foregroundStyle(.tertiary)
            } else {
                lotList(lots)
                    .background(.quinary, in: .rect(cornerRadius: 12))
            }
        }
    }
}

extension HoldingDetailView {
    @ViewBuilder private var plans: some View {
        let header = HStack {
            SectionTitle(holding.plans.isEmpty ? "DCA" : "DCA (\(holding.plans.count))")
            Spacer()
            Button(action: onAddPlan) { Label("New Plan", systemImage: "repeat") }
                .controlSize(.small)
                .help("Add a DCA plan (定投): purchases added automatically every week or every other week")
                .accessibilityIdentifier("addPlan")
        }
        if holding.plans.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                header
                Text("No DCA plans. A plan adds a purchase automatically every week or every other week.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        } else {
        VStack(alignment: .leading, spacing: 8) {
            header
            VStack(spacing: 0) {
                ForEach(holding.plans) { plan in
                    DCARow(plan: plan, isFund: isFund, purchases: holding.lots.filter { $0.planID == plan.id }.count,
                            onEdit: { onEditPlan(plan) })
                        .contextMenu { planActions(plan) }
                    if plan.id != holding.plans.last?.id { Divider().padding(.leading, 44) }
                }
            }
            .padding(.vertical, 4)
            .background(.quinary, in: .rect(cornerRadius: 12))
        }
        }
    }

    @ViewBuilder private func planActions(_ plan: DCAPlan) -> some View {
        Button("Edit Plan…", systemImage: "pencil") { onEditPlan(plan) }
        if !plan.isFinished {
            Button(plan.isPaused ? "Resume Plan" : "Pause Plan", systemImage: plan.isPaused ? "play" : "pause") {
                var p = plan
                p.isPaused.toggle()
                store.updatePlan(p, in: holding.id)
            }
        }
        Divider()
        Button("Delete Plan…", systemImage: "trash", role: .destructive) { local.pendingPlanDelete = plan }
    }

    @ViewBuilder private func lotActions(_ lot: Lot) -> some View {
        Button("Edit Purchase…", systemImage: "pencil") { onEditLot(lot) }
        if let plan = lot.planID.flatMap({ id in holding.plans.first { $0.id == id } }) {
            Button("Edit Its DCA Plan…", systemImage: "repeat") { onEditPlan(plan) }
        }
        Divider()
        Button("Delete Purchase…", systemImage: "trash", role: .destructive) { local.pendingDelete = lot }
    }

    private func lotList(_ lots: [Lot]) -> some View {
        VStack(spacing: 0) {
            ForEach(lots) { lot in
                LotRow(lot: lot, isFund: isFund, plan: lot.planID.flatMap { id in holding.plans.first { $0.id == id } },
                       price: row.pnl.price, digits: row.priceDigits,
                       onEdit: { onEditLot(lot) })
                    .contextMenu { lotActions(lot) }
                if lot.id != lots.last?.id { Divider().padding(.leading, 70) }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

private struct Stat: View {
    let title: String
    let value: String
    var detail: String? = nil
    var color: Color = .primary
    var prominent = false
    /// Blur the value (not the detail) while amounts are hidden.
    var sensitive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(prominent ? .title3.weight(.semibold) : .callout)
                    .sensitive(sensitive)
                if let detail { Text(detail).font(.caption) }
            }
            .foregroundStyle(color)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One purchase: date badge · amount with "shares @ price" · value now · P&L pill.
private struct LotRow: View {
    let lot: Lot
    let isFund: Bool
    /// The plan that added this purchase, if it still exists.
    let plan: DCAPlan?
    /// Latest price, for this purchase's own P&L.
    let price: Double?
    let digits: Int
    let onEdit: () -> Void
    @StateObject private var hover = Hover()
    private final class Hover: ObservableObject { @Published var on = false }

    var body: some View {
        let pnl = price.map { lot.quantity * $0 - lot.cost }
        HStack(spacing: 14) {
            DateBadge(date: DayKey.date(lot.day) ?? .now)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(Fmt.money(lot.cost)).font(.body.weight(.semibold)).sensitive()
                    if lot.planID != nil {
                        Image(systemName: "repeat")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            .help(plan.map { "Added by DCA: \($0.summary(isFund: isFund))" } ?? "Added by a DCA plan")
                            .accessibilityLabel("DCA")
                    }
                }
                HStack(spacing: 4) {
                    Text(Fmt.num(lot.quantity)).sensitive()
                    Text("\(isFund ? "units" : "shares") @ \(Fmt.num(lot.price, digits: digits))")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    now(pnl)
                    PnLPill(pnl: pnl, percent: pnl.map { $0 / lot.cost })
                }
                PnLPill(pnl: pnl, percent: pnl.map { $0 / lot.cost })
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(hover.on ? AnyShapeStyle(.quaternary.opacity(0.5)) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: 8))
        .padding(.horizontal, 4)
        .contentShape(.rect)
        .onHover { hover.on = $0 }
        .onTapGesture(count: 2, perform: onEdit)
        .help("Double-click to edit, or right-click for more")
    }

    /// Current value of this purchase, and the price move since it was bought.
    private func now(_ pnl: Double?) -> some View {
        let move = price.flatMap { p in lot.price > 0 ? p / lot.price - 1 : nil }
        return VStack(alignment: .trailing, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Now").font(.caption).foregroundStyle(.secondary)
                Text(Fmt.money(price.map { lot.quantity * $0 })).font(.callout).sensitive()
            }
            HStack(spacing: 3) {
                if let move, abs(move) > 1e-9 {
                    Image(systemName: move > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 7))
                }
                Text("price \(Fmt.percent(move))")
            }
            .font(.caption)
            .foregroundStyle(Fmt.tint(move) ?? .secondary)
        }
        .frame(minWidth: 110, alignment: .trailing)
        .help("Value now, and the price change since this purchase")
    }
}

/// Calendar-style tile: "DEC / 3 / 2025".
private struct DateBadge: View {
    let date: Date
    var body: some View {
        let s: (Date.FormatStyle) -> String = { f in
            var f = f
            f.locale = Fmt.locale
            f.timeZone = DayKey.calendar.timeZone
            return date.formatted(f)
        }
        // Compact three lines: small caps-size month/year hugging a mid-size day.
        VStack(spacing: -1) {
            Text(s(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.red)
            Text(s(.dateTime.day())).font(.system(size: 15, weight: .semibold))
            Text(s(.dateTime.year())).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
        .frame(width: 40)
        .padding(.vertical, 3)
        .background(.background.opacity(0.7), in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Fmt.date(date))
    }
}

/// This purchase's signed P&L over its percentage, colored like every other P&L figure.
private struct PnLPill: View {
    let pnl: Double?
    let percent: Double?
    var body: some View {
        let tint = Fmt.tint(pnl)
        VStack(alignment: .trailing, spacing: 1) {
            Text(Fmt.signed(pnl)).font(.callout.weight(.semibold)).sensitive()
            Text(Fmt.percent(percent)).font(.caption.weight(.medium))
        }
        .foregroundStyle(tint ?? .secondary)
        .frame(minWidth: 96, alignment: .trailing)
    }
}

/// One DCA plan: icon · schedule and size · next purchase / status.
private struct DCARow: View {
    let plan: DCAPlan
    let isFund: Bool
    /// Purchases this plan has added so far.
    let purchases: Int
    let onEdit: () -> Void
    @StateObject private var hover = Hover()
    private final class Hover: ObservableObject { @Published var on = false }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "repeat")
                .font(.callout.weight(.semibold))
                .foregroundStyle(plan.isPaused || plan.isFinished ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text("\(plan.frequencyText) ·")
                    Text(plan.sizeText(isFund: isFund)).sensitive()
                }
                .font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            status
        }
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(hover.on ? AnyShapeStyle(.quaternary.opacity(0.5)) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: 8))
        .padding(.horizontal, 4)
        .contentShape(.rect)
        .onHover { hover.on = $0 }
        .onTapGesture(count: 2, perform: onEdit)
        .help("Double-click to edit, or right-click for more")
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("planRow")
    }

    private var detail: String {
        var parts = ["Since \(Fmt.format(plan.start, .dateTime.year().month(.abbreviated).day()))"]
        if let end = plan.end { parts.append("until \(Fmt.format(end, .dateTime.year().month(.abbreviated).day()))") }
        parts.append("\(purchases) purchase\(purchases == 1 ? "" : "s")")
        if plan.nonTradingDay == .skip { parts.append("skips holidays") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var status: some View {
        if plan.isFinished {
            Text("Ended").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
        } else if plan.isPaused {
            Text("Paused").font(.caption.weight(.medium)).foregroundStyle(.orange)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.orange.opacity(0.12), in: Capsule())
        } else if let next = plan.nextDay {
            VStack(alignment: .trailing, spacing: 3) {
                Text("Next").font(.caption).foregroundStyle(.secondary)
                Text(Fmt.dayTitle(next)).font(.callout)
            }
        }
    }
}
