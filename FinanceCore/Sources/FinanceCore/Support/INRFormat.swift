import Foundation

/// Indian-style money formatting: ₹12,34,567 and compact ₹12.35 L / ₹1.25 Cr.
public enum INRFormat {
    /// Full amount with Indian digit grouping, e.g. ₹12,34,567.89.
    public static func full(_ value: Double, fractionDigits: Int = 0) -> String {
        let negative = value < 0
        let rounded = (abs(value) * pow(10, Double(fractionDigits))).rounded() / pow(10, Double(fractionDigits))
        var integer = Int(rounded.rounded(.down))
        let fraction = rounded - Double(integer)
        var groups: [String] = []
        let last3 = integer % 1000
        integer /= 1000
        if integer > 0 {
            groups.append(String(format: "%03d", last3))
            while integer > 0 {
                let part = integer % 100
                integer /= 100
                groups.append(integer > 0 ? String(format: "%02d", part) : String(part))
            }
        } else {
            groups.append(String(last3))
        }
        var text = groups.reversed().joined(separator: ",")
        if fractionDigits > 0 {
            let f = String(format: "%.\(fractionDigits)f", fraction)
            text += String(f.dropFirst()) // drop leading "0"
        }
        return (negative ? "−₹" : "₹") + text
    }

    /// Compact amount: ₹950, ₹45.2K, ₹12.35 L, ₹1.25 Cr.
    public static func compact(_ value: Double) -> String {
        let negative = value < 0
        let v = abs(value)
        let body: String
        switch v {
        case 10_000_000...: body = trimmed(v / 10_000_000, digits: v >= 1_000_000_000 ? 0 : 2) + " Cr"
        case 100_000...: body = trimmed(v / 100_000, digits: 2) + " L"
        case 1_000...: body = trimmed(v / 1_000, digits: 1) + "K"
        default: body = trimmed(v, digits: 0)
        }
        return (negative ? "−₹" : "₹") + body
    }

    /// Signed compact amount for changes: +₹1.2 L / −₹45K.
    public static func signedCompact(_ value: Double) -> String {
        value >= 0 ? "+" + compact(value) : compact(value)
    }

    public static func percent(_ value: Double?, digits: Int = 1, signed: Bool = false) -> String {
        guard let value, value.isFinite else { return "—" }
        let s = String(format: "%.\(digits)f%%", value * 100)
        return signed && value >= 0 ? "+" + s : s.replacingOccurrences(of: "-", with: "−")
    }

    private static func trimmed(_ value: Double, digits: Int) -> String {
        var s = String(format: "%.\(digits)f", value)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        return s
    }
}
