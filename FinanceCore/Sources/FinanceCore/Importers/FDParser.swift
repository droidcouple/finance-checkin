import Foundation

/// Parses a fixed deposit receipt / advice and values it as of the import date.
public enum FDParser {
    public static func parse(_ lines: [String], asOf: Date = Date()) -> StatementParseResult {
        var result = StatementParseResult(kind: .fixedDeposit)
        result.pans = Array(Set(lines.flatMap(TextScanner.pans(in:))))
        func amount(_ labels: [String]) -> Double? {
            for l in labels { if let v = TextScanner.value(forLabel: l, in: lines).flatMap({ TextScanner.numbers(in: $0).first }), v > 0 { return v } }
            return nil
        }
        func date(_ labels: [String]) -> Date? {
            for l in labels { if let d = TextScanner.value(forLabel: l, in: lines).flatMap(TextScanner.firstDate(in:)) { return d } }
            return nil
        }
        let principal = amount(["Principal Amount", "Deposit Amount", "Amount of Deposit", "Principal", "Deposit Value", "Amount Deposited"])
        let rate = amount(["Rate of Interest", "Interest Rate", "ROI", "Rate"])
        let start = date(["Value Date", "Deposit Date", "Date of Deposit", "Start Date", "Opening Date", "Issue Date", "Effective Date"])
        let maturity = date(["Maturity Date", "Date of Maturity", "Due Date"])
        let maturityAmount = amount(["Maturity Amount", "Maturity Value", "Amount on Maturity", "Maturity Proceeds"])
        let number = TextScanner.value(forLabel: "Deposit Number", in: lines)
            ?? TextScanner.value(forLabel: "FD Number", in: lines)
            ?? TextScanner.value(forLabel: "FD No", in: lines)
            ?? TextScanner.value(forLabel: "Account Number", in: lines)
            ?? TextScanner.value(forLabel: "Account No", in: lines)
        let account = number.flatMap { TextScanner.firstMatch(#"[0-9A-Z]{5,20}"#, in: $0) }
        let bank = lines.prefix(10).first { $0.lowercased().contains("bank") || $0.lowercased().contains("finance") }
            .map { String(TextScanner.words(in: $0).prefix(40)) }

        guard let principal else {
            result.warnings.append("Couldn't find the deposit amount.")
            return result
        }
        let value = currentValue(principal: principal, ratePercent: rate, start: start, maturity: maturity, maturityAmount: maturityAmount, asOf: asOf)
        let name = "FD" + (bank.map { " · \($0)" } ?? "") + (account.map { " · \($0.suffix(4))" } ?? "")
        result.holdings = [ParsedHolding(assetClass: .fixedDeposit, name: name, account: account, institution: bank,
                                         value: value, invested: principal, interestRate: rate.map { $0 / 100 },
                                         startDate: start, maturityDate: maturity, pan: result.pans.first)]
        if let start {
            result.cashFlows = [ParsedCashFlow(assetClass: .fixedDeposit, account: account, holdingName: name, date: start, amount: principal, kind: .investment, note: "Deposit")]
        } else {
            result.warnings.append("Couldn't find the deposit date, so returns for this FD can't be calculated.")
        }
        result.statementDate = IndianCalendar.startOfDay(asOf)
        return result
    }

    /// Value on `asOf` with quarterly compounding (the norm for Indian bank FDs),
    /// capped at the maturity amount once matured.
    public static func currentValue(principal: Double, ratePercent: Double?, start: Date?, maturity: Date?, maturityAmount: Double?, asOf: Date) -> Double {
        if let maturity, asOf >= maturity { return maturityAmount ?? accrued(principal, ratePercent, start, maturity) }
        guard ratePercent != nil, start != nil else { return principal }
        let v = accrued(principal, ratePercent, start, asOf)
        return maturityAmount.map { min(v, $0) } ?? v
    }

    static func accrued(_ principal: Double, _ ratePercent: Double?, _ start: Date?, _ end: Date) -> Double {
        guard let r = ratePercent, let start, end > start else { return principal }
        let years = Double(IndianCalendar.days(from: start, to: end)) / 365.0
        return principal * pow(1 + r / 100 / 4, 4 * years)
    }
}
