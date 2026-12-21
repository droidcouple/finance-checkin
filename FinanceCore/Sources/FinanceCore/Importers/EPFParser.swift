import Foundation

/// Parses an EPFO member passbook.
///
/// Value = employee + employer share (pension/EPS is excluded because it isn't part of the
/// withdrawable balance). Uses the latest "Closing Balance" when the passbook has one for
/// the last year shown, otherwise opening balance + contributions since.
public enum EPFParser {
    public static func parse(_ lines: [String]) -> StatementParseResult {
        var result = StatementParseResult(kind: .epf)
        result.pans = Array(Set(lines.flatMap(TextScanner.pans(in:))))
        let memberID = (TextScanner.value(forLabel: "Member ID", in: lines) ?? TextScanner.value(forLabel: "Member Id", in: lines))
            .flatMap { TextScanner.firstMatch(#"\b[A-Z]{5}\d{10,22}\b"#, in: $0) }
        let uan = TextScanner.firstMatch(#"(?i)UAN\s*[:\-]?\s*(\d{12})"#, in: lines.prefix(40).joined(separator: " "), group: 1)
        let establishment = TextScanner.value(forLabel: "Establishment ID/Name", in: lines)
            ?? TextScanner.value(forLabel: "Establishment Name", in: lines)
        let account = memberID ?? uan.map { "UAN \($0)" } ?? "EPF"
        let name = "EPF" + (establishment.map { " · " + TextScanner.words(in: $0).prefix(40) } ?? "")

        var balance: (emp: Double, er: Double)?
        var balanceDate: Date?
        var running: (emp: Double, er: Double) = (0, 0)
        var lastDate: Date?
        var flows: [ParsedCashFlow] = []

        for line in lines {
            let lower = line.lowercased()
            let nums = TextScanner.numbers(in: line)

            if lower.contains("closing balance") || lower.contains("opening balance") || lower.hasPrefix("ob ") || lower.contains("ob int") {
                guard nums.count >= 2 else { continue }
                let shares = (emp: nums[nums.count >= 3 ? nums.count - 3 : 0], er: nums[nums.count >= 3 ? nums.count - 2 : 1])
                if lower.contains("closing") {
                    balance = shares
                    balanceDate = TextScanner.dates(in: line).last ?? lastDate
                    running = shares
                } else {
                    running = shares
                    balance = nil
                }
                continue
            }

            if lower.contains("int. updated") || lower.contains("interest") && nums.count >= 2 {
                running.emp += nums[nums.count >= 3 ? nums.count - 3 : 0]
                running.er += nums[nums.count >= 3 ? nums.count - 2 : 1]
                if let d = TextScanner.dates(in: line).last { lastDate = d }
                continue
            }

            // Contribution rows: "Apr-2026  15-05-2026  CR  Cont. For Due-Month 052026  15,000  15,000  1,800  550  1,250"
            let isContribution = lower.contains("cont.") || lower.contains("contribution") || lower.contains("cr ")
            let isWithdrawal = lower.contains("claim") || lower.contains("withdraw") || lower.contains("advance") || lower.hasPrefix("dr ") || lower.contains(" dr ")
            guard (isContribution || isWithdrawal), nums.count >= 3, let date = TextScanner.dates(in: line).last else { continue }
            let emp = nums[nums.count - 3], er = nums[nums.count - 2]
            let total = abs(emp) + abs(er)
            guard total > 0 else { continue }
            lastDate = date
            if isWithdrawal {
                running.emp -= abs(emp); running.er -= abs(er)
                flows.append(ParsedCashFlow(assetClass: .epf, account: account, holdingName: name, date: date, amount: total, kind: .withdrawal, note: "Withdrawal"))
            } else {
                running.emp += abs(emp); running.er += abs(er)
                flows.append(ParsedCashFlow(assetClass: .epf, account: account, holdingName: name, date: date, amount: total, kind: .investment, note: "Contribution"))
            }
        }

        // A closing balance followed by later contributions: running already includes them.
        let value = running.emp + running.er
        let valueFromClosing = balance.map { $0.emp + $0.er }
        let finalValue = (lastDate ?? .distantPast) > (balanceDate ?? .distantPast) ? value : (valueFromClosing ?? value)

        result.statementDate = [lastDate, balanceDate].compactMap { $0 }.max()
        result.cashFlows = flows
        result.holdings = finalValue > 0 ? [ParsedHolding(assetClass: .epf, name: String(name), account: account, institution: "EPFO", value: finalValue, pan: result.pans.first)] : []
        if result.holdings.isEmpty { result.warnings.append("No EPF balance was found in this passbook.") }
        return result
    }
}
