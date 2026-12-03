import SwiftUI
import AssetrackerCore

extension DayKey {
    /// Rows of 7 day keys (Monday first), padded with nil outside the month.
    static func weeks(_ start: String, _ end: String) -> [[String?]] {
        guard let first = date(start) else { return [] }
        let lead = (calendar.component(.weekday, from: first) + 5) % 7
        var cells: [String?] = Array(repeating: nil, count: lead) + range(start, end).map(Optional.some)
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}

/// A form row whose value is a date capsule; clicking it opens a month calendar in a popover.
struct DateField: View {
    let title: String
    @Binding var date: Date
    var latest: Date?
    @StateObject private var model = Model()
    @Environment(\.isEnabled) private var isEnabled

    private final class Model: ObservableObject {
        @Published var open = false
    }

    init(_ title: String, date: Binding<Date>, latest: Date? = nil) {
        self.title = title
        _date = date
        self.latest = latest
    }

    var body: some View {
        LabeledContent(title) {
            Button { model.open.toggle() } label: {
                Label(Fmt.date(date), systemImage: "calendar")
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(model.open ? AnyShapeStyle(Color.accentColor.opacity(0.18))
                                           : AnyShapeStyle(.quaternary.opacity(0.6)), in: .capsule)
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title): \(Fmt.date(date))")
            .popover(isPresented: $model.open, arrowEdge: .bottom) {
                CalendarPicker(selection: DayKey.key(date), latest: latest.map(DayKey.key)) { key in
                    if let d = DayKey.date(key) { date = d }
                    model.open = false
                }
            }
        }
    }
}

/// Monday-first month calendar over day keys. Click a day (or move with the arrow keys and press Return) to pick it;
/// click the month title to jump by month and year. Days after `latest` can't be picked.
struct CalendarPicker: View {
    let selection: String
    let latest: String?
    let onPick: (String) -> Void
    @StateObject private var model: Model
    @FocusState private var focused: Bool

    private final class Model: ObservableObject {
        /// Day the keyboard is on; its month is the one shown.
        @Published var cursor: String
        @Published var choosingMonth = false
        @Published var hovered: String?
        init(cursor: String) { self.cursor = cursor }
    }

    private static let cell: CGFloat = 28
    private static let spacing: CGFloat = 2

    init(selection: String, latest: String?, onPick: @escaping (String) -> Void) {
        self.selection = selection
        self.latest = latest
        self.onPick = onPick
        _model = StateObject(wrappedValue: Model(cursor: selection))
    }

    private var month: String { DayKey.monthStart(model.cursor) }

    private func pickable(_ key: String) -> Bool { latest.map { key <= $0 } ?? true }

    private func setCursor(_ key: String) {
        model.cursor = latest.map { min(key, $0) } ?? key
    }

    private func shiftMonth(_ n: Int) {
        guard let d = DayKey.date(model.cursor),
              let m = DayKey.calendar.date(byAdding: .month, value: n, to: d) else { return }
        setCursor(DayKey.key(m))  // Calendar clamps the 31st to the month's last day
    }

    var body: some View {
        let today = DayKey.key(.now)
        Group {
            if model.choosingMonth {
                MonthPicker(shown: month, current: DayKey.monthStart(today),
                            latest: latest.map(DayKey.monthStart)) { key in
                    setCursor(min(String(key.prefix(8)) + model.cursor.suffix(2), DayKey.monthEnd(key)))
                    model.choosingMonth = false
                }
            } else {
                VStack(spacing: 10) {
                    header
                    grid(today: today)
                    Button("Today") { onPick(today) }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .disabled(!pickable(today))
                        .accessibilityIdentifier("calendarToday")
                }
                .padding(14)
                .frame(width: 236)
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .pageUp, .pageDown, .return]) { press in
            guard !model.choosingMonth else { return .ignored }
            switch press.key {
            case .leftArrow: setCursor(DayKey.adding(-1, to: model.cursor))
            case .rightArrow: setCursor(DayKey.adding(1, to: model.cursor))
            case .upArrow: setCursor(DayKey.adding(-7, to: model.cursor))
            case .downArrow: setCursor(DayKey.adding(7, to: model.cursor))
            case .pageUp: shiftMonth(-1)
            case .pageDown: shiftMonth(1)
            default: if pickable(model.cursor) { onPick(model.cursor) }
            }
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { model.choosingMonth = true } label: {
                HStack(spacing: 4) {
                    Text(Fmt.monthTitle(month)).font(.headline)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Choose a month")
            .accessibilityIdentifier("calendarMonth")
            Spacer()
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 20, height: 20) }
                .accessibilityLabel("Previous month")
                .accessibilityIdentifier("calendarPrev")
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 20, height: 20) }
                .disabled(latest.map { DayKey.monthStart($0) <= month } ?? false)
                .accessibilityLabel("Next month")
                .accessibilityIdentifier("calendarNext")
        }
        .buttonStyle(.borderless)
    }

    private func grid(today: String) -> some View {
        Grid(horizontalSpacing: Self.spacing, verticalSpacing: Self.spacing) {
            GridRow {
                ForEach(Array(Fmt.weekdaySymbols.enumerated()), id: \.offset) { i, s in
                    Text(s).font(.caption.weight(.medium))
                        .foregroundStyle(i >= 5 ? .tertiary : .secondary)
                        .frame(width: Self.cell)
                }
            }
            // Always 6 rows so the popover doesn't resize between months.
            let weeks = DayKey.weeks(month, DayKey.monthEnd(month))
            ForEach(0..<6, id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { col in
                        if row < weeks.count, let key = weeks[row][col] {
                            day(key, weekend: col >= 5, today: today)
                        } else {
                            Color.clear.frame(width: Self.cell, height: Self.cell)
                        }
                    }
                }
            }
        }
    }

    private func day(_ key: String, weekend: Bool, today: String) -> some View {
        let isSelected = key == selection
        let enabled = pickable(key)
        let highlighted = !isSelected && enabled && (key == model.cursor && key != selection || key == model.hovered)
        return Button { onPick(key) } label: {
            Text(String(Int(key.suffix(2)) ?? 0))
                .font(.callout.weight(isSelected || key == today ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isSelected ? AnyShapeStyle(.white)
                                 : !enabled ? AnyShapeStyle(.tertiary)
                                 : weekend ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .frame(width: Self.cell, height: Self.cell)
                .background {
                    if isSelected { Circle().fill(Color.accentColor) }
                    else if highlighted { Circle().fill(Color.accentColor.opacity(0.15)) }
                }
                .overlay {
                    if key == today && !isSelected { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) }
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { inside in
            if inside { model.hovered = key } else if model.hovered == key { model.hovered = nil }
        }
        .accessibilityLabel(Fmt.dayTitle(key))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("calendarDay-\(key)")
    }
}
