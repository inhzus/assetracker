import SwiftUI

enum Fmt {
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
    /// Chinese market convention: red = up, green = down. nil when flat or unknown.
    static func tint(_ v: Double?) -> Color? {
        guard let v, abs(v) > 1e-9 else { return nil }
        return v > 0 ? .red : .green
    }
    static func color(_ v: Double?) -> Color { tint(v) ?? .primary }
}

/// A right-aligned number with an optional secondary line beneath it (table cells).
struct StackedNum: View {
    let top: String
    var topColor: Color = .primary
    var bold = false
    var bottom: String? = nil
    var bottomColor: Color = .secondary
    /// Increased on selected table rows, where red/green would clash with the accent highlight.
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let plain = prominence == .increased
        VStack(alignment: .trailing, spacing: 1) {
            Text(top).fontWeight(bold ? .semibold : .regular)
                .foregroundStyle(plain ? AnyShapeStyle(.primary) : AnyShapeStyle(topColor))
            if let bottom {
                Text(bottom).font(.caption)
                    .foregroundStyle(plain ? AnyShapeStyle(.secondary) : AnyShapeStyle(bottomColor))
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A capsule showing a signed percentage, filled red/green (gray when flat or unknown).
struct ChangePill: View {
    let value: Double?
    var body: some View {
        Text(Fmt.percent(value))
            .font(.callout.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Fmt.tint(value) ?? .gray, in: Capsule())
    }
}
