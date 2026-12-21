import Foundation

public struct ReminderItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case fdMaturity, fdMatured, ppfDeposit }
    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String
    public var dueDate: Date
    public var amount: Double?
    public var profileID: UUID
}

/// FD maturities and PPF yearly deposits, worked out from the latest check-in.
public enum ReminderPlanner {
    /// Minimum PPF deposit per financial year to keep the account active.
    public static let ppfMinimumDeposit = 500.0

    public static func reminders(for portfolio: Portfolio, today: Date = Date(), fdLeadDays: Int = 30) -> [ReminderItem] {
        guard let latest = portfolio.latestCheckIn else { return [] }
        let day = IndianCalendar.startOfDay(today)
        var items: [ReminderItem] = []

        for h in latest.holdings where h.assetClass == .fixedDeposit {
            guard let maturity = h.maturityDate else { continue }
            let days = IndianCalendar.days(from: day, to: maturity)
            let owner = portfolio.profile(id: h.profileID)?.name ?? ""
            if days < 0 {
                items.append(ReminderItem(id: "fd-done-\(h.key)", kind: .fdMatured, title: "\(h.name) has matured",
                                          detail: "Matured \(-days) days ago. Renew it or record the payout. \(owner)",
                                          dueDate: maturity, amount: h.value, profileID: h.profileID))
            } else if days <= max(fdLeadDays, 90) {
                items.append(ReminderItem(id: "fd-\(h.key)", kind: .fdMaturity, title: "\(h.name) matures in \(days) days",
                                          detail: "Decide whether to renew or move the money. \(owner)",
                                          dueDate: maturity, amount: h.value, profileID: h.profileID))
            }
        }

        let fy = IndianCalendar.financialYear(containing: day)
        let fyRange = IndianCalendar.financialYearRange(startingIn: fy)
        for h in latest.holdings where h.assetClass == .ppf {
            if let maturity = h.maturityDate, maturity < day { continue }
            let deposited = portfolio.cashFlows(for: h.key).filter { fyRange.contains($0.date) && $0.kind == .investment }.reduce(0) { $0 + $1.amount }
            let owner = portfolio.profile(id: h.profileID)?.name ?? ""
            let due = fyRange.upperBound
            if deposited < ppfMinimumDeposit {
                items.append(ReminderItem(id: "ppf-\(h.key)-\(fy)", kind: .ppfDeposit,
                                          title: "PPF deposit due for \(IndianCalendar.financialYearLabel(startingIn: fy))",
                                          detail: "At least ₹500 by 31 March keeps the account active. Deposit before the 5th of a month to earn that month's interest. \(owner)",
                                          dueDate: due, amount: ppfMinimumDeposit - deposited, profileID: h.profileID))
            } else if deposited < 150_000 {
                items.append(ReminderItem(id: "ppf-room-\(h.key)-\(fy)", kind: .ppfDeposit,
                                          title: "PPF: \(INRFormat.compact(150_000 - deposited)) of 80C room left",
                                          detail: "Deposited \(INRFormat.full(deposited)) this financial year (limit ₹1,50,000). \(owner)",
                                          dueDate: due, amount: 150_000 - deposited, profileID: h.profileID))
            }
        }
        return items.sorted { $0.dueDate < $1.dueDate }
    }
}
