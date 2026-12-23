import Foundation

public enum AllocationDimension: String, CaseIterable, Identifiable, Sendable {
    case assetClass, profile, sector, marketCap
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .assetClass: return "Asset class"
        case .profile: return "PAN"
        case .sector: return "Sector"
        case .marketCap: return "Market cap"
        }
    }
}

public struct AllocationSlice: Identifiable, Hashable, Sendable {
    public var id: String { label }
    public var label: String
    public var value: Double
    public var share: Double
    public var assetClass: AssetClass?
    public var colorIndex: Int
}

public struct SeriesPoint: Identifiable, Hashable, Sendable {
    public var id: String { "\(series)|\(date.timeIntervalSince1970)" }
    public var series: String
    public var date: Date
    public var value: Double
}

/// What can be plotted in the chart playground.
public enum PlaygroundSeries: Hashable, Identifiable, Sendable {
    case total
    case assetClass(AssetClass)
    case profile(UUID)
    case holding(HoldingKey)
    case index(BenchmarkIndex)

    public var id: String {
        switch self {
        case .total: return "total"
        case .assetClass(let c): return "class:\(c.rawValue)"
        case .profile(let p): return "profile:\(p)"
        case .holding(let k): return "holding:\(k)"
        case .index(let i): return "index:\(i.rawValue)"
        }
    }
}

public enum PlaygroundMode: String, CaseIterable, Identifiable, Sendable {
    case absolute, percentChange, normalised
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .absolute: return "₹ Value"
        case .percentChange: return "% Change"
        case .normalised: return "Rebased to 100"
        }
    }
}

/// Read-only calculations over a portfolio for one scope.
public struct PortfolioAnalytics {
    public let portfolio: Portfolio
    public let scope: PortfolioScope
    public let profiles: Set<UUID>?

    public init(portfolio: Portfolio, scope: PortfolioScope) {
        self.portfolio = portfolio
        self.scope = scope
        self.profiles = portfolio.profileIDs(for: scope)
    }

    public var checkIns: [CheckIn] {
        portfolio.checkIns.filter { !$0.holdings(in: profiles).isEmpty }
    }

    public var latest: CheckIn? { checkIns.last }

    public func previous(to checkIn: CheckIn) -> CheckIn? {
        checkIns.last { $0.date < checkIn.date }
    }

    public func holdings(at checkIn: CheckIn) -> [Holding] { checkIn.holdings(in: profiles) }

    public func total(at checkIn: CheckIn) -> Double { checkIn.total(in: profiles) }

    public func allocation(at checkIn: CheckIn, by dimension: AllocationDimension) -> [AllocationSlice] {
        let hs = holdings(at: checkIn)
        let total = hs.reduce(0) { $0 + $1.value }
        guard total > 0 else { return [] }
        var groups: [String: (Double, AssetClass?, Int)] = [:]
        for h in hs {
            let label: String, cls: AssetClass?, color: Int
            switch dimension {
            case .assetClass:
                label = h.assetClass.displayName; cls = h.assetClass; color = AssetClass.allCases.firstIndex(of: h.assetClass) ?? 0
            case .profile:
                let p = portfolio.profile(id: h.profileID)
                label = p?.name ?? "Unknown"; cls = nil; color = p?.colorIndex ?? 0
            case .sector:
                label = Classifier.sector(for: h, meta: portfolio.meta(for: h)); cls = nil; color = 0
            case .marketCap:
                let b = Classifier.marketCap(for: h, meta: portfolio.meta(for: h))
                label = b.displayName; cls = nil; color = MarketCapBucket.allCases.firstIndex(of: b) ?? 0
            }
            let existing = groups[label]
            groups[label] = ((existing?.0 ?? 0) + h.value, cls, color)
        }
        var slices = groups.map { AllocationSlice(label: $0.key, value: $0.value.0, share: $0.value.0 / total, assetClass: $0.value.1, colorIndex: $0.value.2) }
            .sorted { $0.value > $1.value }
        if dimension == .sector {
            for i in slices.indices { slices[i].colorIndex = i }
        }
        return slices
    }

    public func netWorthSeries() -> [SeriesPoint] {
        checkIns.map { SeriesPoint(series: "Net worth", date: $0.date, value: total(at: $0)) }
    }

    public func classSeries() -> [SeriesPoint] {
        checkIns.flatMap { c in
            AssetClass.allCases.compactMap { cls -> SeriesPoint? in
                let v = holdings(at: c).filter { $0.assetClass == cls }.reduce(0) { $0 + $1.value }
                return v > 0 ? SeriesPoint(series: cls.displayName, date: c.date, value: v) : nil
            }
        }
    }

    public func returns(at checkIn: CheckIn, holdings filter: (Holding) -> Bool = { _ in true }) -> ReturnsSummary {
        ReturnsCalculator(portfolio: portfolio).summary(for: holdings(at: checkIn).filter(filter), at: checkIn)
    }

    public func comparison(from: CheckIn, to: CheckIn) -> CheckInComparison {
        CheckInComparison(portfolio: portfolio, from: from, to: to, profiles: profiles)
    }

    public func label(for series: PlaygroundSeries) -> String {
        switch series {
        case .total: return "Net worth"
        case .assetClass(let c): return c.displayName
        case .profile(let id): return portfolio.profile(id: id)?.name ?? "Profile"
        case .holding(let k):
            return portfolio.checkIns.reversed().lazy.compactMap { $0.holdings.first { $0.key == k }?.name }.first ?? k.identifier
        case .index(let i): return i.displayName
        }
    }

    /// Raw values for a playground series within a date range.
    public func values(for series: PlaygroundSeries, in range: ClosedRange<Date>) -> [SeriesPoint] {
        let name = label(for: series)
        if case .index(let i) = series {
            return (portfolio.indices[i]?.points(in: range) ?? []).map { SeriesPoint(series: name, date: $0.date, value: $0.close) }
        }
        return checkIns.filter { range.contains($0.date) }.compactMap { c in
            let hs = holdings(at: c)
            let v: Double
            switch series {
            case .total: v = hs.reduce(0) { $0 + $1.value }
            case .assetClass(let cls): v = hs.filter { $0.assetClass == cls }.reduce(0) { $0 + $1.value }
            case .profile(let id): v = hs.filter { $0.profileID == id }.reduce(0) { $0 + $1.value }
            case .holding(let k):
                guard let h = c.holdings.first(where: { $0.key == k }) else { return nil }
                v = h.value
            case .index: return nil
            }
            return SeriesPoint(series: name, date: c.date, value: v)
        }
    }

    /// Values transformed for the playground mode.
    public func playground(_ selection: [PlaygroundSeries], range: ClosedRange<Date>, mode: PlaygroundMode) -> [SeriesPoint] {
        selection.flatMap { s -> [SeriesPoint] in
            let raw = values(for: s, in: range)
            guard let base = raw.first?.value, base != 0 else { return mode == .absolute ? raw : [] }
            switch mode {
            case .absolute: return raw
            case .percentChange: return raw.map { SeriesPoint(series: $0.series, date: $0.date, value: ($0.value / base - 1) * 100) }
            case .normalised: return raw.map { SeriesPoint(series: $0.series, date: $0.date, value: $0.value / base * 100) }
            }
        }
    }

    /// Every position seen in any check-in for this scope, latest name first.
    public func allPositions() -> [(key: HoldingKey, name: String, assetClass: AssetClass)] {
        var seen: [HoldingKey: String] = [:]
        for c in checkIns { for h in holdings(at: c) { seen[h.key] = h.name } }
        return seen.map { ($0.key, $0.value, $0.key.assetClass) }.sorted { ($0.assetClass, $0.name) < ($1.assetClass, $1.name) }
    }
}
