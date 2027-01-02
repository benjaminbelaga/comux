import Foundation

/// The one compact count the usage surfaces print: 999 · 340.0k · 2.40M · 189.70B.
public enum CompactNumber {
    public static func format(_ value: Int) -> String {
        let number = Double(value)
        // The lower bounds sit where the smaller unit would round up to « 1000 ».
        if number >= 999_995_000 { return String(format: "%.2fB", number / 1_000_000_000) }
        if number >= 999_950 { return String(format: "%.2fM", number / 1_000_000) }
        if number >= 1_000 { return String(format: "%.1fk", number / 1_000) }
        return "\(value)"
    }
}
