import Foundation

/// Returns for a set of positions up to a check-in, plus what the same money would have
/// earned in an index ("index-equivalent" or public-market-equivalent XIRR).
public struct ReturnsSummary: Sendable {
    /// How the starting point was chosen.
    public enum Basis: Sendable, Equatable {
        /// Recorded cash flows (or a user-entered opening investment) cover the position's history.
        case sinceInvestment
        /// The value at the first check-in is treated as the starting investment.
        case sinceFirstCheckIn(Date)
        case mixed
    }

    public var value: Double
    /// Net money put in over the measured period (including starting values).
    public var netInvested: Double
    public var xirr: Double?
    public var benchmarkXIRR: [BenchmarkIndex: Double] = [:]
    /// Value the same cash flows would have today if invested in the index.
    public var benchmarkValue: [BenchmarkIndex: Double] = [:]
    public var basis: Basis
    public var startDate: Date?

    public var gain: Double { value - netInvested }
    public func alpha(vs index: BenchmarkIndex) -> Double? {
        guard let x = xirr, let b = benchmarkXIRR[index] else { return nil }
        return x - b
    }
}

public struct ReturnsCalculator {
    public let portfolio: Portfolio
    public init(portfolio: Portfolio) { self.portfolio = portfolio }

    /// Investor flows for the given positions, ending with their value at `checkIn`.
    ///
    /// For each position:
    /// 1. If the user entered an opening investment (Holdings → Edit), returns run from that.
    /// 2. Else if a recorded flow predates the position's first check-in, the recorded flows
    ///    are taken as its history.
    /// 3. Otherwise the value at the first check-in it appears in is the starting point,
    ///    plus any flows recorded after that.
    public func flows(for keys: Set<HoldingKey>, upTo checkIn: CheckIn) -> (flows: [XIRR.Flow], basis: ReturnsSummary.Basis, start: Date?) {
        var out: [XIRR.Flow] = []
        var usedInception = false, usedCheckIn = false
        var earliestCheckIn: Date?
        let checkIns = portfolio.checkIns.filter { $0.date <= checkIn.date }

        for key in keys {
            guard let firstSeen = checkIns.first(where: { c in c.holdings.contains { $0.key == key } }),
                  let firstHolding = firstSeen.holdings.first(where: { $0.key == key }) else {
                // Position not present in any check-in up to this date (e.g. fully exited before): use its flows.
                let recorded = portfolio.cashFlows(for: key).filter { $0.date <= checkIn.date }
                out += recorded.map { XIRR.Flow(date: $0.date, amount: -$0.netInvested) }
                continue
            }
            let recorded = portfolio.cashFlows(for: key).filter { $0.date <= checkIn.date }
            if key.assetClass == .cash {
                // Cash earns nothing here: every change in balance is money in or out.
                var previous = 0.0
                for c in checkIns {
                    let v = c.holdings.first { $0.key == key }?.value ?? 0
                    if v != previous { out.append(XIRR.Flow(date: c.date, amount: -(v - previous))) }
                    previous = v
                }
                usedCheckIn = true
                earliestCheckIn = min(earliestCheckIn ?? firstSeen.date, firstSeen.date)
                continue
            }
            let meta = portfolio.meta(for: firstHolding)
            if let opening = meta.openingInvestment, let openingDate = meta.openingDate, opening > 0 {
                out.append(XIRR.Flow(date: openingDate, amount: -opening))
                out += recorded.filter { $0.date > openingDate }.map { XIRR.Flow(date: $0.date, amount: -$0.netInvested) }
                usedInception = true
            } else if let firstFlow = recorded.first, firstFlow.date < firstSeen.date {
                out += recorded.map { XIRR.Flow(date: $0.date, amount: -$0.netInvested) }
                usedInception = true
            } else {
                out.append(XIRR.Flow(date: firstSeen.date, amount: -firstHolding.value))
                out += recorded.filter { $0.date > firstSeen.date }.map { XIRR.Flow(date: $0.date, amount: -$0.netInvested) }
                usedCheckIn = true
                earliestCheckIn = min(earliestCheckIn ?? firstSeen.date, firstSeen.date)
            }
        }
        let basis: ReturnsSummary.Basis = usedInception && usedCheckIn ? .mixed : (usedCheckIn ? .sinceFirstCheckIn(earliestCheckIn ?? checkIn.date) : .sinceInvestment)
        return (out.sorted { $0.date < $1.date }, basis, out.map(\.date).min())
    }

    public func summary(for holdings: [Holding], at checkIn: CheckIn) -> ReturnsSummary {
        let keys = Set(holdings.map(\.key))
        let value = holdings.reduce(0) { $0 + $1.value }
        let (flows, basis, start) = self.flows(for: keys, upTo: checkIn)
        let netInvested = -flows.reduce(0) { $0 + $1.amount }
        let all = flows + [XIRR.Flow(date: checkIn.date, amount: value)]
        var s = ReturnsSummary(value: value, netInvested: netInvested, xirr: XIRR.rate(all), basis: basis, startDate: start)
        for (index, series) in portfolio.indices {
            if let b = Self.indexEquivalent(flows: flows, endDate: checkIn.date, series: series) {
                s.benchmarkValue[index] = b.value
                s.benchmarkXIRR[index] = b.xirr
            }
        }
        return s
    }

    /// Buys index "units" with each investment and sells with each withdrawal, then values
    /// what's left at the end date. Nil when the index history doesn't cover the flows.
    public static func indexEquivalent(flows: [XIRR.Flow], endDate: Date, series: IndexSeries) -> (value: Double, xirr: Double?)? {
        guard !flows.isEmpty, let endLevel = series.close(on: endDate) else { return nil }
        var units = 0.0
        for f in flows {
            guard let level = series.close(on: f.date) else { return nil }
            units += -f.amount / level
        }
        let value = units * endLevel
        return (value, XIRR.rate(flows + [XIRR.Flow(date: endDate, amount: value)]))
    }

    /// Simple index return between two dates.
    public static func indexChange(_ series: IndexSeries, from: Date, to: Date) -> Double? {
        guard let a = series.close(on: from), let b = series.close(on: to), a > 0 else { return nil }
        return b / a - 1
    }
}
