import Foundation

/// Offline classification of holdings for allocation charts.
/// Mutual funds are classified from their scheme name; stocks from a small built-in table
/// of large Nifty constituents. Anything else is "Unclassified" until the user tags it.
public enum Classifier {
    public static func marketCap(for holding: Holding, meta: HoldingMeta) -> MarketCapBucket {
        if let m = meta.marketCap { return m }
        switch holding.assetClass {
        case .mutualFunds: return mutualFundBucket(name: holding.name)
        case .stocks: return holding.isin.flatMap { knownStocks[$0]?.cap } ?? .unclassified
        case .pms: return .multi
        case .epf, .ppf, .fixedDeposit, .cash: return .debt
        }
    }

    public static func sector(for holding: Holding, meta: HoldingMeta) -> String {
        if let s = meta.sector, !s.isEmpty { return s }
        switch holding.assetClass {
        case .stocks: return holding.isin.flatMap { knownStocks[$0]?.sector } ?? "Unclassified"
        case .mutualFunds: return "Mutual Fund · " + mutualFundBucket(name: holding.name).displayName
        case .pms: return "PMS"
        case .epf, .ppf: return "Retirement / Govt schemes"
        case .fixedDeposit: return "Bank deposits"
        case .cash: return "Cash"
        }
    }

    public static func mutualFundBucket(name: String) -> MarketCapBucket {
        let n = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if has("gold", "silver") { return .gold }
        if has("us equity", "nasdaq", "s&p 500", "global", "international", "overseas", "world", "fang") { return .international }
        if has("liquid", "overnight", "money market", "debt", "bond", "gilt", "income", "duration", "credit risk", "banking and psu", "banking & psu", "corporate", "treasury", "floater", "savings fund", "arbitrage") { return .debt }
        if has("small cap", "smallcap") { return .small }
        if has("mid cap", "midcap") && !has("large & mid", "large and mid") { return .mid }
        if has("flexi", "multi cap", "multicap", "large & mid", "large and mid", "focused", "value", "contra", "elss", "tax saver", "hybrid", "balanced", "dividend yield") { return .multi }
        if has("large cap", "largecap", "bluechip", "blue chip", "nifty 50", "sensex", "nifty next 50", "top 100", "index") { return .large }
        return .other
    }

    /// A few of the largest Indian companies, so a fresh import has some sector colour.
    /// Users can tag anything else from the Holdings screen.
    static let knownStocks: [String: (sector: String, cap: MarketCapBucket)] = [
        "INE002A01018": ("Energy", .large),           // Reliance Industries
        "INE040A01034": ("Financials", .large),       // HDFC Bank
        "INE090A01021": ("Financials", .large),       // ICICI Bank
        "INE009A01021": ("Information Technology", .large), // Infosys
        "INE467B01029": ("Information Technology", .large), // TCS
        "INE154A01025": ("Consumer Staples", .large), // ITC
        "INE062A01020": ("Financials", .large),       // State Bank of India
        "INE397D01024": ("Telecom", .large),          // Bharti Airtel
        "INE018A01030": ("Industrials", .large),      // Larsen & Toubro
        "INE237A01028": ("Financials", .large),       // Kotak Mahindra Bank
        "INE030A01027": ("Consumer Staples", .large), // Hindustan Unilever
        "INE238A01034": ("Financials", .large),       // Axis Bank
    ]
}
