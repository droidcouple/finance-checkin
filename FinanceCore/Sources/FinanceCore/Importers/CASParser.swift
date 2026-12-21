import Foundation

/// Parses a Consolidated Account Statement (NSDL/CDSL demat CAS, or CAMS/KFintech MF CAS).
///
/// Statement layouts vary between depositories and over time, so the parser works on
/// patterns that are common to all of them rather than on fixed columns:
/// - every security row carries an ISIN, followed by quantity/units, price/NAV and value,
///   where quantity × price ≈ value;
/// - MF rows may also carry the amount invested (cost) and unrealised gain;
/// - MF transaction rows start with a date and appear under a scheme/ISIN header.
/// Everything parsed is shown on the review screen before it's saved.
public enum CASParser {
    public static func parse(_ lines: [String]) -> StatementParseResult {
        var result = StatementParseResult(kind: .cas)
        result.statementDate = statementDate(in: lines)
        result.pans = orderedUnique(lines.flatMap { line -> [String] in
            TextScanner.pans(in: line)
        })

        var currentPAN: String? = result.pans.count == 1 ? result.pans.first : nil
        var currentFolio: String?
        var currentInstitution: String?
        var lastSecurity: (isin: String, name: String, assetClass: AssetClass)?
        var holdingsByKey: [String: Int] = [:]
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let lower = line.lowercased()

            if lower.contains("pan"), let pan = TextScanner.pans(in: line).first { currentPAN = pan }
            if let folio = folioNumber(in: line) { currentFolio = folio }
            if let inst = institution(in: line) { currentInstitution = inst }

            if let isin = TextScanner.isin(in: line) {
                // Gather the row: names and figures often wrap onto following lines.
                var row = line
                var j = i + 1
                while TextScanner.numbers(in: row).count < 3, j < lines.count, j <= i + 3,
                      TextScanner.isin(in: lines[j]) == nil, TextScanner.leadingDate(in: lines[j]) == nil {
                    row += " " + lines[j]
                    j += 1
                }
                let assetClass: AssetClass = isin.hasPrefix("INF") ? .mutualFunds : .stocks
                let name = securityName(row: row, isin: isin)
                let figures = TextScanner.numbers(in: row)

                if let parsed = figuresToHolding(figures, assetClass: assetClass) {
                    if let folio = TextScanner.firstMatch(#"(?i)folio\s*(?:no\.?|number)?\s*[:\-]?\s*([A-Z0-9/]+)"#, in: row, group: 1) {
                        currentFolio = folio
                    }
                    var h = ParsedHolding(assetClass: assetClass, name: name, isin: isin,
                                          account: assetClass == .mutualFunds ? currentFolio : nil,
                                          institution: assetClass == .mutualFunds ? currentInstitution : nil,
                                          quantity: parsed.quantity, price: parsed.price, value: parsed.value,
                                          invested: parsed.invested, pan: currentPAN)
                    let key = "\(currentPAN ?? "-")|\(isin)|\(h.account ?? "-")"
                    if let existing = holdingsByKey[key] {
                        // Same row repeated (summary + detail sections): keep the one with more detail.
                        if result.holdings[existing].invested == nil, h.invested != nil { result.holdings[existing] = h }
                    } else {
                        if h.name.isEmpty { h.name = isin }
                        holdingsByKey[key] = result.holdings.count
                        result.holdings.append(h)
                    }
                    lastSecurity = (isin, name, assetClass)
                    i = max(i + 1, j)
                    continue
                } else {
                    // ISIN header for a scheme's transaction block (CAMS / KFintech style).
                    lastSecurity = (isin, name, assetClass)
                }
            }

            // MF transaction rows: "12-Jan-2026  SIP Purchase  5,000.00  41.234  121.26  1,234.567"
            if let security = lastSecurity, security.assetClass == .mutualFunds,
               let date = TextScanner.leadingDate(in: line), let flow = transaction(line: line) {
                result.cashFlows.append(ParsedCashFlow(assetClass: .mutualFunds, isin: security.isin, holdingName: security.name,
                                                       date: date, amount: flow.amount, kind: flow.kind, units: flow.units,
                                                       note: flow.description, pan: currentPAN))
            }

            // Closing balance lines in CAMS format: "Closing Unit Balance: 1,234.567 NAV on 30-Nov-2026: INR 98.76 ... Market Value ...: INR 1,21,926.12"
            if lower.contains("closing unit balance"), let security = lastSecurity {
                let units = TextScanner.amount(after: "Closing Unit Balance", in: line)
                let nav = TextScanner.amount(after: "INR", in: TextScanner.stripDates(line))
                let value = (line.range(of: "Market Value", options: .caseInsensitive).map { String(line[$0.upperBound...]) })
                    .flatMap { TextScanner.numbers(in: $0).last }
                let cost = TextScanner.amount(after: "Total Cost Value", in: line) ?? TextScanner.amount(after: "Cost Value", in: line)
                if let value, value > 0 {
                    let key = "\(currentPAN ?? "-")|\(security.isin)|\(currentFolio ?? "-")"
                    let h = ParsedHolding(assetClass: .mutualFunds, name: security.name, isin: security.isin, account: currentFolio,
                                          institution: currentInstitution, quantity: units, price: nav, value: value,
                                          invested: cost, pan: currentPAN)
                    if let existing = holdingsByKey[key] { result.holdings[existing] = h } else {
                        holdingsByKey[key] = result.holdings.count
                        result.holdings.append(h)
                    }
                }
            }
            i += 1
        }

        if result.holdings.isEmpty {
            result.warnings.append("No holdings were recognised. Check that this is a CAS and that the PDF isn't a scanned image.")
        }
        if result.statementDate == nil {
            result.warnings.append("Couldn't find the statement date. Please set it before saving.")
        }
        return result
    }

    // MARK: Pieces

    static func statementDate(in lines: [String]) -> Date? {
        for line in lines.prefix(60) {
            let lower = line.lowercased()
            if lower.contains("period") || lower.contains(" to ") || lower.contains("as on") || lower.contains("as of") || lower.contains("statement") {
                let ds = TextScanner.dates(in: line)
                if let last = ds.last { return last }
            }
        }
        return lines.prefix(30).compactMap { TextScanner.dates(in: $0).last }.first
    }

    struct Figures { var quantity: Double?; var price: Double?; var value: Double; var invested: Double? }

    /// Finds quantity × price ≈ value among the row's numbers; the rest may include cost and gain.
    static func figuresToHolding(_ numbers: [Double], assetClass: AssetClass) -> Figures? {
        let nums = numbers.filter { $0.isFinite }
        guard nums.count >= 2 else { return nil }
        var best: (q: Int, p: Int, v: Int)?
        for v in stride(from: nums.count - 1, through: 0, by: -1) where nums[v] > 0 {
            for q in 0..<nums.count where q != v && nums[q] > 0 {
                for p in 0..<nums.count where p != v && p != q && nums[p] > 0 {
                    let product = nums[q] * nums[p]
                    if abs(product - nums[v]) <= max(1, nums[v] * 0.005) {
                        // Prefer the arrangement where quantity comes before price.
                        if best == nil || (q < p && !(best!.q < best!.p)) { best = (q, p, v) }
                    }
                }
            }
            if best != nil { break }
        }
        guard let b = best else {
            // No consistent triple: take the last positive figure as value if it's plausibly an amount.
            guard let value = nums.last(where: { $0 > 0 }), nums.count >= 3 else { return nil }
            return Figures(quantity: nil, price: nil, value: value, invested: nil)
        }
        let value = nums[b.v]
        let remaining = nums.enumerated().filter { ![b.q, b.p, b.v].contains($0.offset) }.map(\.element)
        var invested: Double?
        if assetClass == .mutualFunds {
            // Cost + unrealised gain = value.
            outer: for a in remaining where a > 0 {
                for g in remaining where g != a || remaining.filter({ $0 == a }).count > 1 {
                    if abs(a + g - value) <= max(1, value * 0.002) { invested = a; break outer }
                }
            }
            if invested == nil, remaining.count == 1, let a = remaining.first, a > value * 0.1, a < value * 10 { invested = a }
        }
        return Figures(quantity: nums[b.q], price: nums[b.p], value: value, invested: invested)
    }

    static func securityName(row: String, isin: String) -> String {
        var text = row.replacingOccurrences(of: isin, with: " ")
        if let r = text.range(of: #"(?i)folio\s*(?:no\.?|number)?\s*[:\-]?\s*[A-Z0-9/]+"#, options: .regularExpression) { text.removeSubrange(r) }
        var name = TextScanner.words(in: text)
        name = name.replacingOccurrences(of: #"(?i)\b(ISIN|NAV|INR|Rs\.?|--|-)\b"#, with: " ", options: .regularExpression)
        name = name.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " -:#.,"))
        if let r = name.range(of: #"^[A-Z0-9]+\s*-\s*"#, options: .regularExpression), name[r].count <= 10 { name.removeSubrange(r) } // scheme codes like "B92Z - "
        return name
    }

    struct Transaction { var amount: Double; var units: Double?; var kind: CashFlow.Kind; var description: String }

    static func transaction(line: String) -> Transaction? {
        let description = TextScanner.words(in: line)
        let d = description.lowercased()
        if d.contains("stamp duty") || d.contains("stt") || d.contains("tds") || d.hasPrefix("***") || d.contains("opening") || d.contains("closing") { return nil }
        let nums = TextScanner.numbers(in: line)
        // Rows end with: amount, units, NAV, unit balance. Anything before (e.g. "Instalment No 12") is description.
        let amountIndex = nums.count >= 4 ? nums.count - 4 : 0
        guard nums.indices.contains(amountIndex) else { return nil }
        let first = nums[amountIndex]
        guard first != 0 else { return nil }
        let units = nums.count > amountIndex + 1 ? nums[amountIndex + 1] : nil
        let outflowWords = ["redemption", "redeem", "switch out", "switch-out", "swp", "withdraw", "sell", "transfer out"]
        let incomeWords = ["dividend paid", "idcw paid", "payout"]
        let kind: CashFlow.Kind
        if incomeWords.contains(where: d.contains) { kind = .income }
        else if first < 0 || (units ?? 0) < 0 || outflowWords.contains(where: d.contains) { kind = .withdrawal }
        else if d.contains("reinvest") { return nil } // dividend reinvestment: no new money
        else { kind = .investment }
        return Transaction(amount: abs(first), units: units.map(abs), kind: kind, description: description)
    }

    static func folioNumber(in line: String) -> String? {
        TextScanner.firstMatch(#"(?i)^\s*folio\s*(?:no\.?|number)?\s*[:\-]\s*([A-Z0-9/ ]+?)(?:\s{2,}|$|\s+PAN)"#, in: line, group: 1)?.trimmingCharacters(in: .whitespaces)
    }

    static func institution(in line: String) -> String? {
        let l = line.lowercased()
        guard l.hasSuffix("mutual fund") || l.hasSuffix("mutual fund ltd") || (l.contains("mutual fund") && line.count < 60 && TextScanner.isin(in: line) == nil) else { return nil }
        return line.trimmingCharacters(in: .whitespaces)
    }

    static func orderedUnique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
