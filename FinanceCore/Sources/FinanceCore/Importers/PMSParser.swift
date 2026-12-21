import Foundation

/// Parses a Portfolio Management Service statement into one position per strategy.
public enum PMSParser {
    public static func parse(_ lines: [String]) -> StatementParseResult {
        var result = StatementParseResult(kind: .pms)
        result.pans = Array(Set(lines.flatMap(TextScanner.pans(in:))))
        func amount(_ labels: [String]) -> Double? {
            for l in labels {
                for line in lines where line.range(of: l, options: .caseInsensitive) != nil {
                    if let v = TextScanner.amount(after: l, in: line), v > 0 { return v }
                }
            }
            return nil
        }
        let value = amount(["Closing Portfolio Value", "Portfolio Value", "Closing Market Value", "Total Market Value", "Market Value", "Closing Value", "Net Asset Value", "Total Portfolio"])
        let invested = amount(["Net Capital Contribution", "Capital Contribution", "Net Investment", "Corpus", "Capital Invested", "Total Inflow"])
        let provider = lines.prefix(10).first { $0.lowercased().contains("portfolio management") || $0.lowercased().contains("asset management") || $0.lowercased().contains("capital") }
            .map { String(TextScanner.words(in: $0).prefix(50)) }
        let strategy = (TextScanner.value(forLabel: "Strategy", in: lines) ?? TextScanner.value(forLabel: "Product", in: lines))
            .map { String(TextScanner.words(in: $0).prefix(40)) }
        let client = (TextScanner.value(forLabel: "Client Code", in: lines) ?? TextScanner.value(forLabel: "Client ID", in: lines) ?? TextScanner.value(forLabel: "Account No", in: lines))
            .flatMap { TextScanner.firstMatch(#"[A-Z0-9]{4,20}"#, in: $0) }

        let periodLine = lines.prefix(40).first { l in
            let x = l.lowercased(); return x.contains("period") || x.contains("as on") || x.contains("as of") || x.contains("statement date")
        }
        result.statementDate = periodLine.flatMap { TextScanner.dates(in: $0).last }

        // Capital flow rows: "05-Jan-2026  Capital Inflow  10,00,000.00" / "Withdrawal" / "Addition"
        for line in lines {
            guard let date = TextScanner.leadingDate(in: line) else { continue }
            let l = line.lowercased()
            let isIn = l.contains("inflow") || l.contains("addition") || l.contains("capital in") || l.contains("contribution")
            let isOut = l.contains("outflow") || l.contains("withdrawal") || l.contains("redemption") || l.contains("capital out")
            guard isIn || isOut, let amt = TextScanner.numbers(in: line).first(where: { $0 != 0 }) else { continue }
            result.cashFlows.append(ParsedCashFlow(assetClass: .pms, account: client, holdingName: strategy ?? "PMS", date: date, amount: abs(amt),
                                                   kind: isOut ? .withdrawal : .investment, note: TextScanner.words(in: line)))
        }

        guard let value else {
            result.warnings.append("Couldn't find the portfolio value.")
            return result
        }
        let name = ["PMS", provider, strategy].compactMap { $0 }.joined(separator: " · ")
        result.holdings = [ParsedHolding(assetClass: .pms, name: name, account: client ?? strategy, institution: provider, value: value, invested: invested, pan: result.pans.first)]
        // Flows must reference the same key as the holding.
        for i in result.cashFlows.indices {
            result.cashFlows[i].account = client ?? strategy
            result.cashFlows[i].holdingName = name
        }
        if result.statementDate == nil { result.warnings.append("Couldn't find the statement date. Please set it before saving.") }
        return result
    }
}
