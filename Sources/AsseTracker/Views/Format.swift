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
    /// Parses user input, tolerating thousands separators and surrounding spaces.
    static func parse(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces))
    }
    /// Chinese market convention: red = up, green = down.
    static func color(_ v: Double?) -> Color {
        guard let v, abs(v) > 1e-9 else { return .primary }
        return v > 0 ? .red : .green
    }
}
