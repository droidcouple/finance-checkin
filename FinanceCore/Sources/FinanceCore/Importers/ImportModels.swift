import Foundation

/// A holding read from a statement, before it's assigned to a profile and committed.
/// The import review screen lets the user edit or exclude any of these.
public struct ParsedHolding: Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var include = true
    public var assetClass: AssetClass
    public var name: String
    public var isin: String?
    public var account: String?
    public var institution: String?
    public var quantity: Double?
    public var price: Double?
    public var value: Double
    public var invested: Double?
    public var interestRate: Double?
    public var startDate: Date?
    public var maturityDate: Date?
    /// Owner PAN when the statement says which holder a section belongs to.
    public var pan: String?

    public init(assetClass: AssetClass, name: String, isin: String? = nil, account: String? = nil, institution: String? = nil,
                quantity: Double? = nil, price: Double? = nil, value: Double, invested: Double? = nil,
                interestRate: Double? = nil, startDate: Date? = nil, maturityDate: Date? = nil, pan: String? = nil) {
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
        self.pan = pan
    }

    var identifier: String { Holding.identifier(isin: isin, account: account, name: name, assetClass: assetClass) }
}

public struct ParsedCashFlow: Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var assetClass: AssetClass
    /// Identifies the holding the flow belongs to, the same way `Holding.key` does.
    public var isin: String?
    public var account: String?
    public var holdingName: String
    public var date: Date
    public var amount: Double
    public var kind: CashFlow.Kind
    public var units: Double?
    public var note: String?
    public var pan: String?

    public init(assetClass: AssetClass, isin: String? = nil, account: String? = nil, holdingName: String, date: Date,
                amount: Double, kind: CashFlow.Kind, units: Double? = nil, note: String? = nil, pan: String? = nil) {
        self.assetClass = assetClass
        self.isin = isin
        self.account = account
        self.holdingName = holdingName
        self.date = date
        self.amount = abs(amount)
        self.kind = kind
        self.units = units
        self.note = note
        self.pan = pan
    }

    var identifier: String { Holding.identifier(isin: isin, account: account, name: holdingName, assetClass: assetClass) }
}

/// What a parser found in a statement.
public struct StatementParseResult: Sendable {
    public var kind: StatementKind
    public var statementDate: Date?
    public var pans: [String] = []
    public var investorName: String?
    public var holdings: [ParsedHolding] = []
    public var cashFlows: [ParsedCashFlow] = []
    public var warnings: [String] = []

    public init(kind: StatementKind) { self.kind = kind }

    public var totalValue: Double { holdings.filter(\.include).reduce(0) { $0 + $1.value } }

    /// Which existing holdings this import supersedes.
    /// A CAS is a complete picture of a PAN's demat + MF holdings, so it replaces them all
    /// (positions you sold disappear). Other statements cover a single account.
    public var replacesWholeClasses: Set<AssetClass> {
        kind == .cas ? [.stocks, .mutualFunds] : []
    }

    /// Turns the reviewed result into something `Portfolio.apply` can commit.
    /// - Parameters:
    ///   - profileForPAN: resolves a PAN printed on the statement to a profile id.
    ///   - defaultProfile: used for rows without a recognised PAN.
    public func makeBatch(statementDate: Date, defaultProfile: UUID, profileForPAN: (String) -> UUID?,
                          fileName: String, fileDigest: String?) -> ImportBatch {
        func profile(_ pan: String?) -> UUID { pan.flatMap(profileForPAN) ?? defaultProfile }

        let included = holdings.filter(\.include)
        let holdingModels = included.map { p in
            Holding(profileID: profile(p.pan), assetClass: p.assetClass, name: p.name, isin: p.isin, account: p.account,
                    institution: p.institution, quantity: p.quantity, price: p.price, value: p.value, invested: p.invested,
                    interestRate: p.interestRate, startDate: p.startDate, maturityDate: p.maturityDate)
        }
        let flows = cashFlows.map { f in
            CashFlow(key: HoldingKey(profileID: profile(f.pan), assetClass: f.assetClass, identifier: f.identifier),
                     date: f.date, amount: f.amount, kind: f.kind, units: f.units, note: f.note)
        }
        let profilesTouched = Set(holdingModels.map(\.profileID)).union([defaultProfile])
        let scope: ImportScope = replacesWholeClasses.isEmpty ? .keys : .classes(replacesWholeClasses, profileIDs: profilesTouched)
        let record = ImportRecord(kind: kind, fileName: fileName, profileID: profilesTouched.count == 1 ? profilesTouched.first : nil,
                                  statementDate: statementDate, fileDigest: fileDigest)
        return ImportBatch(statementDate: statementDate, scope: scope, holdings: holdingModels, cashFlows: flows, records: [record])
    }
}

public enum ImportScope: Sendable {
    /// Replace every holding of these classes for these profiles.
    case classes(Set<AssetClass>, profileIDs: Set<UUID>)
    /// Replace only holdings with the same key as an imported one.
    case keys
}

public struct ImportBatch: Sendable {
    public var statementDate: Date
    public var scope: ImportScope
    public var holdings: [Holding]
    public var cashFlows: [CashFlow]
    public var removedKeys: Set<HoldingKey> = []
    public var records: [ImportRecord]

    public init(statementDate: Date, scope: ImportScope, holdings: [Holding], cashFlows: [CashFlow], removedKeys: Set<HoldingKey> = [], records: [ImportRecord]) {
        self.statementDate = statementDate
        self.scope = scope
        self.holdings = holdings
        self.cashFlows = cashFlows
        self.removedKeys = removedKeys
        self.records = records
    }
}

public enum StatementParser {
    /// Parses statement text (one string per PDF page) with the parser for `kind`.
    public static func parse(_ pages: [String], as kind: StatementKind, asOf: Date = Date()) -> StatementParseResult {
        let lines = TextScanner.lines(from: pages)
        switch kind {
        case .cas: return CASParser.parse(lines)
        case .epf: return EPFParser.parse(lines)
        case .ppf: return PPFParser.parse(lines)
        case .fixedDeposit: return FDParser.parse(lines, asOf: asOf)
        case .pms: return PMSParser.parse(lines)
        case .manual: return StatementParseResult(kind: .manual)
        }
    }

    /// Best guess at what kind of statement some text is, so the user doesn't have to pick.
    public static func detectKind(_ pages: [String]) -> StatementKind? {
        let text = pages.prefix(2).joined(separator: "\n").lowercased()
        if text.contains("consolidated account statement") || text.contains("nsdl") && text.contains("cdsl") || text.contains("cams") && text.contains("folio") { return .cas }
        if text.contains("member passbook") || text.contains("employees' provident fund") || text.contains("employees provident fund") || text.contains("uan") && text.contains("pension") { return .epf }
        if text.contains("public provident fund") || text.contains("ppf account") { return .ppf }
        if text.contains("portfolio management") || text.contains(" pms ") { return .pms }
        if text.contains("fixed deposit") || text.contains("term deposit") || text.contains("maturity amount") { return .fixedDeposit }
        if text.contains("isin") { return .cas }
        return nil
    }
}
