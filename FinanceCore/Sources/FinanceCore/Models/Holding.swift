import Foundation

/// A position as recorded in one check-in.
public struct Holding: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var profileID: UUID
    public var assetClass: AssetClass
    public var name: String
    /// ISIN for securities (stocks, mutual funds, ETFs).
    public var isin: String?
    /// Folio, DP/client id, FD number, PPF account, UAN/member id or PMS client code.
    public var account: String?
    /// Institution: bank, AMC, depository participant or PMS provider.
    public var institution: String?
    public var quantity: Double?
    public var price: Double?
    /// Current value in INR as of the check-in date.
    public var value: Double
    /// Cost / amount invested, when the statement provides it.
    public var invested: Double?
    public var interestRate: Double?
    public var startDate: Date?
    public var maturityDate: Date?

    public init(
        id: UUID = UUID(), profileID: UUID, assetClass: AssetClass, name: String,
        isin: String? = nil, account: String? = nil, institution: String? = nil,
        quantity: Double? = nil, price: Double? = nil, value: Double, invested: Double? = nil,
        interestRate: Double? = nil, startDate: Date? = nil, maturityDate: Date? = nil
    ) {
        self.id = id
        self.profileID = profileID
        self.assetClass = assetClass
        self.name = name
        self.isin = isin
        self.account = account
        self.institution = institution
        self.quantity = quantity
        self.price = price
        self.value = value
        self.invested = invested
        self.interestRate = interestRate
        self.startDate = startDate
        self.maturityDate = maturityDate
    }

    /// Stable identity of the position across check-ins.
    /// Securities are identified by ISIN (so the same share held via Groww and Zerodha
    /// is one position per PAN); everything else by account number, falling back to name.
    public var key: HoldingKey {
        HoldingKey(profileID: profileID, assetClass: assetClass, identifier: Self.identifier(isin: isin, account: account, name: name, assetClass: assetClass))
    }

    static func identifier(isin: String?, account: String?, name: String, assetClass: AssetClass) -> String {
        if let isin, !isin.isEmpty, assetClass == .stocks || assetClass == .mutualFunds { return isin.uppercased() }
        if let account, !account.isEmpty { return account.uppercased() }
        return name.lowercased().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    public var gain: Double? { invested.map { value - $0 } }
    public var gainPercent: Double? {
        guard let invested, invested > 0 else { return nil }
        return (value - invested) / invested
    }
}

public struct HoldingKey: Hashable, Codable, Sendable, CustomStringConvertible {
    public var profileID: UUID
    public var assetClass: AssetClass
    public var identifier: String

    public init(profileID: UUID, assetClass: AssetClass, identifier: String) {
        self.profileID = profileID
        self.assetClass = assetClass
        self.identifier = identifier
    }

    public var description: String { "\(profileID.uuidString)|\(assetClass.rawValue)|\(identifier)" }
}

/// User-editable metadata for a position or security, kept outside check-ins so it
/// survives every future import.
public struct HoldingMeta: Codable, Hashable, Sendable {
    public var sector: String?
    public var marketCap: MarketCapBucket?
    /// Optional cost basis + date the user knows but the statement doesn't carry.
    /// When set, returns for this position are measured from this investment.
    public var openingInvestment: Double?
    public var openingDate: Date?
    public var note: String?

    public init(sector: String? = nil, marketCap: MarketCapBucket? = nil, openingInvestment: Double? = nil, openingDate: Date? = nil, note: String? = nil) {
        self.sector = sector
        self.marketCap = marketCap
        self.openingInvestment = openingInvestment
        self.openingDate = openingDate
        self.note = note
    }

    public var isEmpty: Bool { sector == nil && marketCap == nil && openingInvestment == nil && openingDate == nil && (note ?? "").isEmpty }
}
