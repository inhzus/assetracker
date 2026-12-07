import SwiftUI
import AssetrackerCore

enum Fmt {
    /// The UI is English, so dates are formatted in English regardless of the system locale.
    static let locale = Locale(identifier: "en_US")

    private static func style(_ base: Date.FormatStyle) -> Date.FormatStyle {
        var s = base
        s.locale = locale
        s.timeZone = DayKey.calendar.timeZone
        return s
    }
    static func format(_ key: String, _ base: Date.FormatStyle) -> String {
        DayKey.date(key).map { $0.formatted(style(base)) } ?? key
    }
    /// "December 2026"
    static func monthTitle(_ key: String) -> String { format(key, .dateTime.year().month(.wide)) }
    /// "Dec 2026"
    static func shortMonth(_ key: String) -> String { format(key, .dateTime.year().month(.abbreviated)) }
    /// "Dec"
    static func monthName(_ key: String) -> String { format(key, .dateTime.month(.abbreviated)) }
    /// "2026"
    static func year(_ key: String) -> String { String(key.prefix(4)) }
    /// A calendar cell's period, compact: "Dec 3", "Dec 2026" or "2026".
    static func bucket(_ key: String, _ g: DailyPnL.Granularity) -> String {
        switch g {
        case .day: shortDay(key)
        case .month: shortMonth(key)
        case .year: year(key)
        }
    }
    /// A calendar cell's period as a heading: "Thu, Dec 3", "December 2026" or "2026".
    static func bucketTitle(_ key: String, _ g: DailyPnL.Granularity) -> String {
        switch g {
        case .day: dayTitle(key)
        case .month: monthTitle(key)
        case .year: year(key)
        }
    }
    /// "Dec 3"
    static func shortDay(_ key: String) -> String { format(key, .dateTime.month(.abbreviated).day()) }
    /// "Thu, Dec 3"
    static func dayTitle(_ key: String) -> String { format(key, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    /// "Oct 8, 2026"
    /// "Dec 3, 2026" for a day key.
    static func day(_ key: String) -> String { format(key, .dateTime.year().month(.abbreviated).day()) }
    static func date(_ d: Date) -> String { d.formatted(style(.dateTime.year().month(.abbreviated).day())) }
    /// Chart axis labels: "Oct 18"
    static var axisDay: Date.FormatStyle { style(.dateTime.month(.abbreviated).day()) }
    /// Chart axis labels for long ranges: "Feb '26"
    static var axisMonth: Date.VerbatimFormatStyle {
        Date.VerbatimFormatStyle(format: "\(month: .abbreviated) '\(year: .twoDigits)", locale: locale,
                                 timeZone: DayKey.calendar.timeZone, calendar: Calendar(identifier: .gregorian))
    }
    /// The quote's trading day as a `yyyy-MM-dd` key: stock rows carry `yyyyMMddHHmmss`, fund rows `yyyy-MM-dd`.
    static func quoteDay(_ q: Quote) -> String? {
        let t = q.time
        if t.count == 14, t.allSatisfy(\.isNumber) {
            let c = Array(t)
            return "\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8]))"
        }
        return t.count == 10 && DayKey.date(t) != nil ? t : nil
    }
    /// When the quote is from: "NAV · Wed, Dec 2" for funds, "Thu, Dec 3 · 15:00" for stocks.
    static func quoteTime(_ q: Quote, isFund: Bool) -> String {
        guard let day = quoteDay(q) else { return q.displayTime }
        if isFund { return "NAV · \(dayTitle(day))" }
        let c = Array(q.time)
        return c.count == 14 ? "\(dayTitle(day)) · \(String(c[8..<10])):\(String(c[10..<12]))" : dayTitle(day)
    }
    /// Monday-first single-letter weekday names in English.
    static var weekdaySymbols: [String] {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = locale
        let s = cal.veryShortStandaloneWeekdaySymbols  // Sunday first
        return Array(s[1...] + s[..<1])
    }

    static func num(_ v: Double?, digits: Int = 2) -> String {
        guard let v else { return "—" }
        return v.formatted(.number.precision(.fractionLength(digits)).grouping(.automatic))
    }
    static func signed(_ v: Double?, digits: Int = 2) -> String {
        guard let v else { return "—" }
        return v.formatted(.number.precision(.fractionLength(digits)).sign(strategy: .always(includingZero: false)))
    }
    static func percent(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always(includingZero: false)))
    }
    /// Unsigned percentage, e.g. a portfolio weight.
    static func share(_ v: Double) -> String {
        v.formatted(.percent.precision(.fractionLength(1)))
    }
    static func money(_ v: Double?) -> String {
        guard let v else { return "—" }
        return "¥" + num(v)
    }
    /// Locale-independent, ungrouped number for prefilling editable fields (round-trips through `parse`).
    static func plain(_ v: Double) -> String {
        v.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...6)))
    }
    /// Parses user input, tolerating thousands separators and surrounding spaces.
    static func parse(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }
    /// Gains and losses in the colors chosen in Settings (default: the Chinese convention, red = up,
    /// green = down). nil when flat or unknown. Views showing these re-render via `.id(upColor)` in ContentView.
    static func tint(_ v: Double?) -> Color? {
        guard let v, abs(v) > 1e-9 else { return nil }
        let up: Color = upColor == .red ? .red : .green
        let down: Color = upColor == .red ? .green : .red
        return v > 0 ? up : down
    }
    static var upColor: UpColor {
        UserDefaults.standard.string(forKey: SettingsKey.upColor).flatMap(UpColor.init(rawValue:)) ?? .default
    }
    static func color(_ v: Double?) -> Color { tint(v) ?? .primary }
}

/// Blurs money amounts and quantities while "Hide Amounts" is on (⌘⇧H). The text keeps its size, so layouts
/// don't shift, and its accessibility label becomes "Hidden" so the value isn't exposed there either.
private struct Sensitive: ViewModifier {
    var enabled = true
    @AppStorage(SettingsKey.hideAmounts) private var hide = false

    func body(content: Content) -> some View {
        if enabled && hide {
            content.blur(radius: 6).accessibilityLabel("Hidden")
        } else {
            content
        }
    }
}

extension View {
    /// Blurs this view while amounts are hidden. `enabled: false` leaves it untouched.
    func sensitive(_ enabled: Bool = true) -> some View { modifier(Sensitive(enabled: enabled)) }
}

/// A right-aligned number with an optional secondary line beneath it (table cells).
struct StackedNum: View {
    let top: String
    var topColor: Color = .primary
    var bold = false
    var bottom: String? = nil
    var bottomColor: Color = .secondary
    /// Blur the top / bottom line while amounts are hidden.
    var sensitiveTop = false
    var sensitiveBottom = false
    /// Increased on selected table rows, where red/green would clash with the accent highlight.
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let plain = prominence == .increased
        VStack(alignment: .trailing, spacing: 1) {
            Text(top).fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(topColor))
                .sensitive(sensitiveTop)
            if let bottom {
                Text(bottom).font(.caption)
                    .foregroundStyle(plain ? AnyShapeStyle(.secondary) : AnyShapeStyle(bottomColor))
                    .sensitive(sensitiveBottom)
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A capsule showing a signed percentage, tinted red/green (gray when flat or unknown).
struct ChangePill: View {
    let value: Double?
    var body: some View {
        let tint = Fmt.tint(value)
        Text(Fmt.percent(value))
            .font(.callout.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint ?? .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background((tint ?? .gray).opacity(0.14), in: Capsule())
    }
}
