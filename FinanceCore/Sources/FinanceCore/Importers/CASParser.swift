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
    /// Which part of a sectioned (CDSL-style) CAS a line belongs to.
    enum Section { case preamble, equityHoldings, fundHoldings, transactions }

    public static func parse(_ lines: [String]) -> StatementParseResult {
        var result = StatementParseResult(kind: .cas)
        result.statementDate = statementDate(in: lines)
        result.pans = orderedUnique(lines.flatMap { line -> [String] in
            TextScanner.pans(in: line)
        })

        // CDSL statements repeat every ISIN in their transaction pages and in per-folio
        // description blocks. When the document has holdings-table headers, only rows inside
        // those tables are read.
        let sectioned = lines.contains { isEquityHoldingsHeader($0) || isFundHoldingsHeader($0) }
        var section: Section = .preamble
        var skippedRows = 0

        var currentPAN: String? = result.pans.count == 1 ? result.pans.first : nil
        var currentFolio: String?
        var currentInstitution: String?
        var lastSecurity: (isin: String, name: String, assetClass: AssetClass)?
        var holdingsByKey: [String: Int] = [:]
        var i = 0

        func add(_ h: ParsedHolding) {
            let key = "\(h.pan ?? "-")|\(h.isin ?? h.name)|\(h.account ?? "-")"
            if let existing = holdingsByKey[key] {
                // Same row repeated (summary + detail sections): keep the one with more detail.
                if result.holdings[existing].invested == nil, h.invested != nil { result.holdings[existing] = h }
            } else {
                holdingsByKey[key] = result.holdings.count
                result.holdings.append(h)
            }
        }

        while i < lines.count {
            let line = lines[i]
            let lower = line.lowercased()

            if lower.contains("pan"), let pan = TextScanner.pans(in: line).first { currentPAN = pan }
            if let folio = folioNumber(in: line) { currentFolio = folio }
            if let inst = institution(in: line) { currentInstitution = inst }

            if sectioned {
                if isEquityHoldingsHeader(line) { section = .equityHoldings }
                else if isFundHoldingsHeader(line) { section = .fundHoldings }
                else if isTransactionsHeader(line) { section = .transactions }
            }

            if let isin = TextScanner.isin(in: line) {
                // Gather the row: names and figures can wrap onto following lines.
                var row = line
                var j = i + 1
                while TextScanner.numbers(in: stripLongIntegers(row)).count < 3, j < lines.count, j <= i + 3,
                      TextScanner.isin(in: lines[j]) == nil, TextScanner.leadingDate(in: lines[j]) == nil {
                    row += "  " + lines[j]
                    j += 1
                }
                let assetClass: AssetClass = isin.hasPrefix("INF") ? .mutualFunds : .stocks

                if sectioned {
                    switch section {
                    case .equityHoldings:
                        if let h = cdslEquityRow(row, isin: isin, assetClass: assetClass, pan: currentPAN) {
                            add(h)
                            i = max(i + 1, j)
                            continue
                        }
                        skippedRows += 1
                    case .fundHoldings:
                        if let h = cdslFundRow(row, isin: isin, pan: currentPAN) {
                            add(h)
                            i = max(i + 1, j)
                            continue
                        }
                        skippedRows += 1
                    case .preamble, .transactions:
                        break
                    }
                    i += 1
                    continue
                }

                let name = securityName(row: row, isin: isin)
                let figures = TextScanner.numbers(in: stripLongIntegers(row))
                if let parsed = figuresToHolding(figures, assetClass: assetClass) {
                    if let folio = TextScanner.firstMatch(#"(?i)folio\s*(?:no\.?|number)?\s*[:\-]?\s*([A-Z0-9/]+)"#, in: row, group: 1) {
                        currentFolio = folio
                    }
                    add(ParsedHolding(assetClass: assetClass, name: name.isEmpty ? isin : name, isin: isin,
                                      account: assetClass == .mutualFunds ? currentFolio : nil,
                                      institution: assetClass == .mutualFunds ? currentInstitution : nil,
                                      quantity: parsed.quantity, price: parsed.price, value: parsed.value,
                                      invested: parsed.invested, pan: currentPAN))
                    lastSecurity = (isin, name, assetClass)
                    i = max(i + 1, j)
                    continue
                } else {
                    // ISIN header for a scheme's transaction block (CAMS / KFintech style).
                    lastSecurity = (isin, name, assetClass)
                }
            }

            // MF transaction rows: "12-Jan-2026  SIP Purchase  5,000.00  41.234  121.26  1,234.567"
            if !sectioned, let security = lastSecurity, security.assetClass == .mutualFunds,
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

        if skippedRows > 0 {
            result.warnings.append("\(skippedRows) row(s) in the holdings tables couldn't be read. Add them by hand if they're missing below.")
        }
        if result.holdings.isEmpty {
            result.warnings.append("No holdings were recognised. Check that this is a CAS and that the PDF isn't a scanned image.")
        }
        if result.statementDate == nil {
            result.warnings.append("Couldn't find the statement date. Please set it before saving.")
        }
        return result
    }

    // MARK: Sectioned (CDSL) layout

    static func isEquityHoldingsHeader(_ line: String) -> Bool {
        line.range(of: #"(?i)holding\s+statement\s+as\s+on"#, options: .regularExpression) != nil
    }

    static func isFundHoldingsHeader(_ line: String) -> Bool {
        line.range(of: #"(?i)mutual\s+fund\s+units\s+held"#, options: .regularExpression) != nil
    }

    static func isTransactionsHeader(_ line: String) -> Bool {
        let l = line.lowercased()
        if l.contains("statement of transactions") || l.contains("transaction details") { return true }
        // Per-account transaction pages start with "DP Name : <broker>  BO ID : <16 chars>".
        return l.contains("dp name") && (l.contains("bo id") || l.contains("dpid")) && !l.contains("client id")
    }

    /// Cells of a laid-out row: text runs separated by two or more spaces.
    static func cells(_ row: String) -> [String] {
        row.components(separatedBy: "  ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func isDataCell(_ cell: String) -> Bool {
        cell == "--" || cell == "-" || cell.range(of: #"^-?(?:[\d,]+(?:\.\d+)?|\.\d+)$"#, options: .regularExpression) != nil
    }

    /// CDSL demat holdings row:
    /// ISIN | Security | Current Bal | Frozen | Pledge | Pledge Setup | Free Bal | Market Price | Value.
    /// Quantity is the first balance column, price and value are the last two cells
    /// (balance columns can all be "--" for unexercised rights).
    static func cdslEquityRow(_ row: String, isin: String, assetClass: AssetClass, pan: String?) -> ParsedHolding? {
        let afterISIN = row.range(of: isin).map { String(row[$0.upperBound...]) } ?? row
        let parts = cells(afterISIN)
        if let dataStart = parts.firstIndex(where: isDataCell), parts.count - dataStart >= 3,
           let price = TextScanner.parseNumber(parts[parts.count - 2]), let value = TextScanner.parseNumber(parts[parts.count - 1]), value >= 0 {
            let name = parts[..<dataStart].filter { $0 != "@" }.joined(separator: " ")
            let quantity = TextScanner.parseNumber(parts[dataStart]) ?? 0
            return ParsedHolding(assetClass: assetClass, name: cleanName(name, isin: isin), isin: isin,
                                 quantity: quantity, price: price, value: value, pan: pan)
        }
        // Cells weren't separable: fall back to quantity × price ≈ value.
        guard let f = figuresToHolding(TextScanner.numbers(in: stripLongIntegers(afterISIN)), assetClass: assetClass) else { return nil }
        return ParsedHolding(assetClass: assetClass, name: securityName(row: row, isin: isin), isin: isin,
                             quantity: f.quantity, price: f.price, value: f.value, pan: pan)
    }

    /// CDSL "MUTUAL FUND UNITS HELD" row, name before ISIN:
    /// Scheme | ISIN | Folio | [ARN or DIRECT] | Units | NAV | [Invested] | Value | [TER, commission, profit, return %].
    static func cdslFundRow(_ row: String, isin: String, pan: String?) -> ParsedHolding? {
        let parts = cells(row)
        if let isinIndex = parts.firstIndex(where: { $0.contains(isin) }), isinIndex + 1 < parts.count {
            let name = (parts[..<isinIndex] + [parts[isinIndex].replacingOccurrences(of: isin, with: "")])
                .joined(separator: " ").trimmingCharacters(in: .whitespaces)
            var folioEnd = isinIndex + 1
            var folio = parts[folioEnd]
            // A long folio can leave its "/0" tail in a cell of its own.
            if folioEnd + 1 < parts.count, folio.hasSuffix("/"),
               parts[folioEnd + 1].range(of: #"^\d{1,3}$"#, options: .regularExpression) != nil {
                folio += parts[folioEnd + 1]
                folioEnd += 1
            }
            let hasDistributionColumn = folioEnd + 1 < parts.count && !isDataCell(parts[folioEnd + 1])
            let dataStart = folioEnd + 1 + (hasDistributionColumn ? 1 : 0)
            let numerics = dataStart < parts.count ? parts[dataStart...].filter(isDataCell).compactMap(TextScanner.parseNumber) : []
            if numerics.count >= 3 {
                let units = numerics[0], nav = numerics[1]
                // Value is the column that matches units × NAV. Statements without an
                // "invested" column put it third; others put invested third and value fourth.
                if let valueIndex = numerics.indices.dropFirst(2).first(where: { abs(units * nav - numerics[$0]) <= max(1, numerics[$0] * 0.02) }) {
                    let invested = valueIndex >= 3 ? numerics[valueIndex - 1] : nil
                    return ParsedHolding(assetClass: .mutualFunds, name: cleanName(name, isin: isin), isin: isin, account: folio,
                                         quantity: units, price: nav, value: numerics[valueIndex],
                                         invested: invested.flatMap { $0 > 0 ? $0 : nil }, pan: pan)
                }
            }
        }
        guard let f = figuresToHolding(TextScanner.numbers(in: stripLongIntegers(row)), assetClass: .mutualFunds) else { return nil }
        let folio = TextScanner.firstMatch(#"\b\d{4,}(?:/\d+)?\b"#, in: row.replacingOccurrences(of: isin, with: " "))
        return ParsedHolding(assetClass: .mutualFunds, name: securityName(row: row, isin: isin), isin: isin, account: folio,
                             quantity: f.quantity, price: f.price, value: f.value, invested: f.invested, pan: pan)
    }

    static func cleanName(_ raw: String, isin: String) -> String {
        var name = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -:#.,@"))
        if let r = name.range(of: #"^[A-Z0-9]{2,6}\s*-\s*"#, options: .regularExpression) { name.removeSubrange(r) } // scheme code prefix
        // CDSL appends the share type: "RELIANCE INDUSTRIES LTD#EQUITY SHARES".
        if let r = name.range(of: #"\s*#.*$"#, options: .regularExpression), r.lowerBound > name.startIndex { name.removeSubrange(r) }
        name = name.replacingOccurrences(of: "#", with: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return name.isEmpty ? isin : name
    }

    /// Folio numbers, BO IDs and client IDs are long bare integers; they are never amounts.
    static func stripLongIntegers(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<![\d.,])\d{7,}(?![\d.,])"#, with: " ", options: .regularExpression)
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
