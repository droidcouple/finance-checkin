import Foundation

/// The kinds of holdings Finance Checkin tracks.
public enum AssetClass: String, Codable, CaseIterable, Identifiable, Sendable, Comparable {
    case stocks
    case mutualFunds
    case pms
    case epf
    case ppf
    case fixedDeposit
    case cash

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stocks: return "Stocks"
        case .mutualFunds: return "Mutual Funds"
        case .pms: return "PMS"
        case .epf: return "EPF"
        case .ppf: return "PPF"
        case .fixedDeposit: return "Fixed Deposits"
        case .cash: return "Cash"
        }
    }

    /// SF Symbol name used across the UI.
    public var symbolName: String {
        switch self {
        case .stocks: return "chart.line.uptrend.xyaxis"
        case .mutualFunds: return "chart.pie.fill"
        case .pms: return "briefcase.fill"
        case .epf: return "building.columns.fill"
        case .ppf: return "leaf.fill"
        case .fixedDeposit: return "lock.square.stack.fill"
        case .cash: return "indianrupeesign.circle.fill"
        }
    }

    /// Market-linked classes are the ones it makes sense to benchmark against an index.
    public var isMarketLinked: Bool {
        switch self {
        case .stocks, .mutualFunds, .pms: return true
        default: return false
        }
    }

    private var sortIndex: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: AssetClass, rhs: AssetClass) -> Bool { lhs.sortIndex < rhs.sortIndex }
}

/// Market-capitalisation bucket used for allocation charts.
public enum MarketCapBucket: String, Codable, CaseIterable, Identifiable, Sendable {
    case large, mid, small, multi, debt, gold, international, other, unclassified
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .large: return "Large Cap"
        case .mid: return "Mid Cap"
        case .small: return "Small Cap"
        case .multi: return "Flexi / Multi Cap"
        case .debt: return "Debt & Fixed Income"
        case .gold: return "Gold"
        case .international: return "International"
        case .other: return "Other"
        case .unclassified: return "Unclassified"
        }
    }
}
