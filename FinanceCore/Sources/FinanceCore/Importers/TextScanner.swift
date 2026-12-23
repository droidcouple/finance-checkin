import Foundation

/// Helpers shared by the statement parsers: line splitting, Indian number and date parsing.
public enum TextScanner {
    public static func lines(from pages: [String]) -> [String] {
        pages.flatMap { $0.components(separatedBy: .newlines) }
            .map { $0.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\t", with: " ") }
            .map { $0.replacingOccurrences(of: #" {2,}"#, with: "  ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: Numbers

    /// Matches amounts like 1,23,456.78 / 1234 / (1,234.50) / -12.5. Not dates, not ISINs.
    private static let numberRegex = try! NSRegularExpression(pattern: #"(?<![\w/-])\(?-?(?:(?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d+)?|\.\d+)\)?(?![\w/-]|\.\d)"#)

    public static func numbers(in line: String) -> [Double] {
        let cleaned = stripDates(stripIdentifiers(line))
        let ns = cleaned as NSString
        return numberRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)).compactMap {
            parseNumber(ns.substring(with: $0.range))
        }
    }

    public static func parseNumber(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        s = s.replacingOccurrences(of: "₹", with: "").replacingOccurrences(of: "INR", with: "").replacingOccurrences(of: "Rs.", with: "").replacingOccurrences(of: "Rs", with: "")
        s = s.trimmingCharacters(in: .whitespaces)
        var negative = false
        if s.hasPrefix("(") && s.hasSuffix(")") { negative = true; s = String(s.dropFirst().dropLast()) }
        if s.hasSuffix("Cr") || s.hasSuffix("CR") { negative = true; s = String(s.dropLast(2)) }
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        s = s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Double(s) else { return nil }
        return negative ? -v : v
    }

    /// The first amount after a label, e.g. amount(after: "Maturity Amount", in: line).
    public static func amount(after label: String, in line: String) -> Double? {
        guard let r = line.range(of: label, options: .caseInsensitive) else { return nil }
        return numbers(in: String(line[r.upperBound...])).first
    }

    // MARK: Identifiers

    public static let isinPattern = #"\bIN[EF0-9][A-Z0-9]{8}[0-9]\b"#
    public static let panPattern = #"\b[A-Z]{3}[PCHFATBLJG][A-Z][0-9]{4}[A-Z]\b"#

    public static func isin(in line: String) -> String? { firstMatch(isinPattern, in: line) }
    public static func pans(in line: String) -> [String] { allMatches(panPattern, in: line) }

    /// Removes ISINs and PANs so their digits aren't read as amounts.
    static func stripIdentifiers(_ line: String) -> String {
        line.replacingOccurrences(of: isinPattern, with: " ", options: .regularExpression)
            .replacingOccurrences(of: panPattern, with: " ", options: .regularExpression)
    }

    public static func firstMatch(_ pattern: String, in text: String, group: Int = 0) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: group), in: text) else { return nil }
        return String(text[r])
    }

    public static func allMatches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    // MARK: Dates

    private static let datePatterns: [(regex: String, formats: [String])] = [
        (#"\b\d{1,2}[-/ ](?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*[-/ ,]+\d{4}\b"#, ["dd-MMM-yyyy", "d-MMM-yyyy", "dd MMM yyyy", "d MMM yyyy", "dd/MMM/yyyy", "dd-MMMM-yyyy", "d MMMM yyyy", "dd MMMM yyyy", "dd MMM, yyyy"]),
        (#"\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]* \d{1,2},? \d{4}\b"#, ["MMM d, yyyy", "MMM dd, yyyy", "MMMM d, yyyy", "MMM d yyyy"]),
        (#"\b\d{4}-\d{2}-\d{2}\b"#, ["yyyy-MM-dd"]),
        (#"\b\d{1,2}[-/.]\d{1,2}[-/.]\d{4}\b"#, ["dd-MM-yyyy", "dd/MM/yyyy", "dd.MM.yyyy", "d/M/yyyy", "d-M-yyyy"]),
        (#"\b\d{1,2}-(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)-\d{2}\b"#, ["dd-MMM-yy"]),
    ]

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = IndianCalendar.timeZone
        f.calendar = IndianCalendar.calendar
        f.dateFormat = format
        f.isLenient = false
        return f
    }

    private static let formatters: [String: DateFormatter] = {
        var d: [String: DateFormatter] = [:]
        for p in datePatterns { for f in p.formats { d[f] = formatter(f) } }
        return d
    }()

    /// Parses a date written in any of the formats Indian statements use.
    public static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "Sept", with: "Sep")
        for p in datePatterns {
            for format in p.formats {
                let candidate = format.contains("MMM") && !format.contains("MMMM") ? normaliseMonthCase(s) : s
                if let d = formatters[format]?.date(from: candidate) { return IndianCalendar.startOfDay(d) }
            }
        }
        return nil
    }

    /// "15-JAN-2026" → "15-Jan-2026", "DECEMBER" → "December".
    private static func normaliseMonthCase(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "[A-Za-z]+") else { return s }
        var out = s
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let r = Range(m.range, in: out) else { continue }
            let word = out[r]
            out.replaceSubrange(r, with: word.prefix(1).uppercased() + word.dropFirst().lowercased())
        }
        return out
    }

    /// All dates appearing in a line, in order.
    public static func dates(in line: String) -> [Date] {
        var found: [(Int, Date)] = []
        var taken: [NSRange] = []
        for p in datePatterns {
            guard let re = try? NSRegularExpression(pattern: p.regex, options: [.caseInsensitive]) else { continue }
            for m in re.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                if taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
                guard let r = Range(m.range, in: line), let d = parseDate(String(line[r])) else { continue }
                found.append((m.range.location, d))
                taken.append(m.range)
            }
        }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }

    public static func firstDate(in line: String) -> Date? { dates(in: line).first }

    /// True when the line begins with a date (typical transaction row).
    public static func leadingDate(in line: String) -> Date? {
        for p in datePatterns {
            guard let re = try? NSRegularExpression(pattern: "^" + p.regex.dropFirst(2), options: [.caseInsensitive]),
                  let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let r = Range(m.range, in: line) else { continue }
            if let d = parseDate(String(line[r])) { return d }
        }
        return nil
    }

    /// Text of a line with dates removed so their digits aren't read as amounts.
    public static func stripDates(_ line: String) -> String {
        var s = line
        for p in datePatterns {
            s = s.replacingOccurrences(of: p.regex, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return s
    }

    /// Text of a line without numbers, dates or identifiers: useful for names/descriptions.
    public static func words(in line: String) -> String {
        stripDates(stripIdentifiers(line))
            .replacingOccurrences(of: #"\(?-?\d[\d,]*(?:\.\d+)?\)?"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -:|*"))
    }

    /// Value following "label:" on the same line, or on the next line if the label ends the line.
    public static func value(forLabel label: String, in lines: [String]) -> String? {
        for (i, line) in lines.enumerated() {
            guard let r = line.range(of: label, options: .caseInsensitive) else { continue }
            var rest = String(line[r.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " :.-\t"))
            if rest.isEmpty, i + 1 < lines.count { rest = lines[i + 1] }
            if !rest.isEmpty { return rest }
        }
        return nil
    }
}

