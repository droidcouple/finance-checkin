import Foundation

/// The difference between two check-ins for a scope: totals, allocation shift and per-holding changes.
public struct CheckInComparison: Sendable {
    public enum Status: String, Sendable, CaseIterable {
        case new, exited, increased, decreased, unchanged
        public var displayName: String {
            switch self {
            case .new: return "New"
            case .exited: return "Exited"
            case .increased: return "Added to"
            case .decreased: return "Reduced"
            case .unchanged: return "Held"
            }
        }
    }

    public struct HoldingChange: Identifiable, Sendable {
        public var id: HoldingKey { key }
        public var key: HoldingKey
        public var name: String
        public var assetClass: AssetClass
        public var status: Status
        public var fromValue: Double
        public var toValue: Double
        public var fromQuantity: Double?
        public var toQuantity: Double?
        public var fromPrice: Double?
        public var toPrice: Double?
        public var change: Double { toValue - fromValue }
        public var changePercent: Double? { fromValue > 0 ? change / fromValue : nil }
        /// Part of the change explained by price moves (old quantity × price change).
        public var priceEffect: Double? {
            guard let q = fromQuantity, let p0 = fromPrice, let p1 = toPrice, status != .new, status != .exited else { return nil }
            return q * (p1 - p0)
        }
    }

    public struct ClassChange: Identifiable, Sendable {
        public var id: AssetClass { assetClass }
        public var assetClass: AssetClass
        public var fromValue: Double
        public var toValue: Double
        public var fromShare: Double
        public var toShare: Double
        public var change: Double { toValue - fromValue }
        public var shareChange: Double { toShare - fromShare }
    }

    public var from: CheckIn
    public var to: CheckIn
    public var fromTotal: Double
    public var toTotal: Double
    /// New money put in (− taken out) between the two dates, from recorded cash flows
    /// plus the value of positions that newly appeared without recorded flows.
    public var netNewMoney: Double
    public var classes: [ClassChange]
    public var holdings: [HoldingChange]
    public var benchmarkChange: [BenchmarkIndex: Double] = [:]

    public var change: Double { toTotal - fromTotal }
    public var changePercent: Double? { fromTotal > 0 ? change / fromTotal : nil }
    /// Change not explained by new money: market movement, interest, dividends reinvested.
    public var growth: Double { change - netNewMoney }
    /// Simple return on the starting value, adjusted for mid-period flows (Modified Dietz, half-weight).
    public var periodReturn: Double? {
        let base = fromTotal + netNewMoney / 2
        return base > 0 ? growth / base : nil
    }
    public var days: Int { IndianCalendar.days(from: from.date, to: to.date) }

    public func holdings(with status: Status) -> [HoldingChange] { holdings.filter { $0.status == status } }
    public var topGainers: [HoldingChange] { holdings.filter { $0.change > 0 && $0.status != .new }.sorted { $0.change > $1.change } }
    public var topLosers: [HoldingChange] { holdings.filter { $0.change < 0 && $0.status != .exited }.sorted { $0.change < $1.change } }

    public init(portfolio: Portfolio, from: CheckIn, to: CheckIn, profiles: Set<UUID>?) {
        self.from = from
        self.to = to
        let a = from.holdings(in: profiles), b = to.holdings(in: profiles)
        fromTotal = a.reduce(0) { $0 + $1.value }
        toTotal = b.reduce(0) { $0 + $1.value }

        let aByKey = Dictionary(a.map { ($0.key, $0) }, uniquingKeysWith: { x, _ in x })
        let bByKey = Dictionary(b.map { ($0.key, $0) }, uniquingKeysWith: { x, _ in x })
        var changes: [HoldingChange] = []
        for key in Set(aByKey.keys).union(bByKey.keys) {
            let x = aByKey[key], y = bByKey[key]
            let fromValue = x?.value ?? 0, toValue = y?.value ?? 0
            let status: Status
            if x == nil { status = .new }
            else if y == nil { status = .exited }
            else if let q0 = x?.quantity, let q1 = y?.quantity, q0 > 0 {
                status = q1 > q0 * 1.0001 ? .increased : (q1 < q0 * 0.9999 ? .decreased : .unchanged)
            } else {
                status = .unchanged
            }
            changes.append(HoldingChange(key: key, name: (y ?? x)!.name, assetClass: key.assetClass, status: status,
                                         fromValue: fromValue, toValue: toValue, fromQuantity: x?.quantity, toQuantity: y?.quantity,
                                         fromPrice: x?.price, toPrice: y?.price))
        }
        holdings = changes.sorted { abs($0.change) > abs($1.change) }

        let fromTotal = self.fromTotal, toTotal = self.toTotal
        classes = AssetClass.allCases.compactMap { c in
            let f = a.filter { $0.assetClass == c }.reduce(0) { $0 + $1.value }
            let t = b.filter { $0.assetClass == c }.reduce(0) { $0 + $1.value }
            guard f > 0 || t > 0 else { return nil }
            return ClassChange(assetClass: c, fromValue: f, toValue: t,
                               fromShare: fromTotal > 0 ? f / fromTotal : 0, toShare: toTotal > 0 ? t / toTotal : 0)
        }

        // New money: recorded flows in (from, to] for positions in scope; for positions that
        // appear or disappear without any recorded flows, use their value as the flow.
        let keysInScope = Set(aByKey.keys).union(bByKey.keys)
        let flows = portfolio.cashFlows.filter { keysInScope.contains($0.key) && $0.date > from.date && $0.date <= to.date }
        let keysWithFlows = Set(flows.map(\.key))
        var newMoney = flows.reduce(0) { $0 + $1.netInvested }
        for c in changes where !keysWithFlows.contains(c.key) {
            if c.assetClass == .cash { newMoney += c.change; continue } // cash moves are savings/spending, not growth
            if c.status == .new { newMoney += c.toValue }
            if c.status == .exited { newMoney -= c.fromValue }
            // Quantity changes without flows (e.g. CAS without transactions): value the units bought/sold at the new price.
            if c.status == .increased || c.status == .decreased, let q0 = c.fromQuantity, let q1 = c.toQuantity, let p = c.toPrice,
               c.key.assetClass == .stocks || c.key.assetClass == .mutualFunds {
                // A split or bonus changes quantity and price inversely with no new money.
                if let p0 = c.fromPrice, p > 0, q0 > 0, abs((q1 / q0) / (p0 / p) - 1) < 0.05 { continue }
                newMoney += (q1 - q0) * p
            }
        }
        netNewMoney = newMoney

        for (index, series) in portfolio.indices {
            if let ch = ReturnsCalculator.indexChange(series, from: from.date, to: to.date) { benchmarkChange[index] = ch }
        }
    }
}
