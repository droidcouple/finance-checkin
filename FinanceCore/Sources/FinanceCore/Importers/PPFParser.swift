import Foundation

/// Parses a PPF account statement / passbook from any bank or post office.
///
/// Rows start with a date and end with the running balance. Rather than relying on which
/// column a figure sits in, each row's movement is worked out from the change in balance:
/// interest credits are growth, everything else is a deposit or withdrawal.
public enum PPFParser {
    public static func parse(_ lines: [String]) -> StatementParseResult {
        var result = StatementParseResult(kind: .ppf)
        result.pans = Array(Set(lines.flatMap(TextScanner.pans(in:))))
        let header = lines.prefix(40).joined(separator: " ")
        let account = TextScanner.firstMatch(#"(?i)(?:account|a/c)\s*(?:no\.?|number)?\s*[:\-]?\s*([0-9X*]{6,20})"#, in: header, group: 1)
        let bank = lines.prefix(15).first { $0.lowercased().contains("bank") || $0.lowercased().contains("post office") }
            .map { TextScanner.words(in: $0) }
        let openingDate = TextScanner.value(forLabel: "Date of Opening", in: lines).flatMap(TextScanner.firstDate(in:))
            ?? TextScanner.value(forLabel: "Account Open Date", in: lines).flatMap(TextScanner.firstDate(in:))
        let name = "PPF" + (bank.map { " · \($0.prefix(40))" } ?? "")

        var previousBalance: Double?
        var lastBalance: Double?
        var lastDate: Date?
        for line in lines {
            let lower = line.lowercased()
            if lower.contains("opening balance") || lower.contains("balance b/f") || lower.contains("brought forward") {
                if let b = TextScanner.numbers(in: line).last { previousBalance = b; lastBalance = b }
                if let d = TextScanner.dates(in: line).last { lastDate = d }
                continue
            }
            guard let date = TextScanner.leadingDate(in: line) else { continue }
            let nums = TextScanner.numbers(in: line)
            guard let balance = nums.last, nums.count >= 2 else { continue }
            let delta: Double
            if let prev = previousBalance { delta = balance - prev } else {
                // First row without an opening balance: the movement is the other figure.
                delta = nums[nums.count - 2]
            }
            previousBalance = balance
            lastBalance = balance
            lastDate = date
            guard abs(delta) >= 0.5 else { continue }
            if lower.contains("int") && (lower.contains("interest") || lower.contains("int.") || lower.contains("int cr") || lower.contains("int pd")) {
                continue // interest credited: growth, not a cash flow
            }
            result.cashFlows.append(ParsedCashFlow(assetClass: .ppf, account: account, holdingName: name, date: date, amount: abs(delta),
                                                   kind: delta > 0 ? .investment : .withdrawal, note: TextScanner.words(in: line)))
        }

        result.statementDate = lastDate
        if let lastBalance, lastBalance > 0 {
            let maturity = openingDate.map { d -> Date in
                // PPF matures 15 full financial years after the end of the FY in which it was opened.
                let fy = IndianCalendar.financialYear(containing: d)
                return IndianCalendar.date(fy + 16, 4, 1)
            }
            result.holdings = [ParsedHolding(assetClass: .ppf, name: name, account: account, institution: bank,
                                             value: lastBalance, interestRate: nil, startDate: openingDate, maturityDate: maturity,
                                             pan: result.pans.first)]
        } else {
            result.warnings.append("No PPF balance was found in this statement.")
        }
        return result
    }
}
