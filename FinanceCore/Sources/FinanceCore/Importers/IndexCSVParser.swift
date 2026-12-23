import Foundation

/// Reads index history CSVs downloaded from NSE (niftyindices.com / nseindia.com) or BSE.
/// Only the date and closing value are used. Columns are found by header name.
public enum IndexCSVParser {
    public enum ParseError: Error, LocalizedError {
        case noHeader, noRows
        public var errorDescription: String? {
            switch self {
            case .noHeader: return "This file doesn't look like an index history CSV (no Date/Close columns)."
            case .noRows: return "No price rows were found in this file."
            }
        }
    }

    public static func parse(_ text: String) throws -> [IndexPoint] {
        let rows = text.components(separatedBy: .newlines).map(splitCSV).filter { !$0.allSatisfy { $0.isEmpty } }
        guard let headerIndex = rows.firstIndex(where: { r in r.contains { $0.lowercased().contains("date") } && r.contains { $0.lowercased().contains("close") } }) else {
            throw ParseError.noHeader
        }
        let header = rows[headerIndex].map { $0.lowercased() }
        guard let dateCol = header.firstIndex(where: { $0.contains("date") }),
              let closeCol = header.firstIndex(where: { $0 == "close" || $0.hasPrefix("close") || $0.contains("closing") }) else { throw ParseError.noHeader }
        var points: [IndexPoint] = []
        for row in rows[(headerIndex + 1)...] where row.count > max(dateCol, closeCol) {
            guard let d = TextScanner.parseDate(row[dateCol].replacingOccurrences(of: "\"", with: "")) ?? TextScanner.firstDate(in: row[dateCol]),
                  let c = TextScanner.parseNumber(row[closeCol]), c > 0 else { continue }
            points.append(IndexPoint(date: d, close: c))
        }
        guard !points.isEmpty else { throw ParseError.noRows }
        return points.sorted { $0.date < $1.date }
    }

    /// Guesses which index a file is for from its name or contents.
    public static func guessIndex(fileName: String, text: String) -> BenchmarkIndex? {
        let s = (fileName + " " + text.prefix(400)).lowercased()
        if s.contains("sensex") || s.contains("bse") { return .sensex }
        if s.contains("nifty") || s.contains("nse") { return .nifty50 }
        return nil
    }

    static func splitCSV(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" { inQuotes.toggle() }
            else if ch == "," && !inQuotes { fields.append(current.trimmingCharacters(in: .whitespaces)); current = "" }
            else { current.append(ch) }
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
    }
}
