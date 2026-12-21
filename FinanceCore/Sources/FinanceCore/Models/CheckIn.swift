import Foundation

/// Where a check-in's data came from. Only metadata is kept: never the file itself.
public struct ImportRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: StatementKind
    public var fileName: String
    public var profileID: UUID?
    public var statementDate: Date
    public var importedAt: Date
    /// SHA-256 of the file, to warn about importing the same statement twice.
    public var fileDigest: String?

    public init(id: UUID = UUID(), kind: StatementKind, fileName: String, profileID: UUID?, statementDate: Date, importedAt: Date = Date(), fileDigest: String? = nil) {
        self.id = id
        self.kind = kind
        self.fileName = fileName
        self.profileID = profileID
        self.statementDate = statementDate
        self.importedAt = importedAt
        self.fileDigest = fileDigest
    }
}

public enum StatementKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case cas, epf, ppf, fixedDeposit, pms, manual
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .cas: return "CAS (CDSL / NSDL / CAMS / KFintech)"
        case .epf: return "EPF passbook"
        case .ppf: return "PPF statement"
        case .fixedDeposit: return "FD receipt / advice"
        case .pms: return "PMS statement"
        case .manual: return "Manual entry"
        }
    }
    public var shortName: String {
        switch self {
        case .cas: return "CAS"
        case .epf: return "EPF"
        case .ppf: return "PPF"
        case .fixedDeposit: return "FD"
        case .pms: return "PMS"
        case .manual: return "Manual"
        }
    }
}

/// A dated snapshot of the whole portfolio. Every import creates (or updates) one.
/// Holdings not covered by an import are carried forward from the previous check-in,
/// so each check-in shows complete net worth.
public struct CheckIn: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// The "as of" date: the statement date of the import that created it.
    public var date: Date
    public var createdAt: Date
    public var note: String
    public var holdings: [Holding]
    public var imports: [ImportRecord]

    public init(id: UUID = UUID(), date: Date, createdAt: Date = Date(), note: String = "", holdings: [Holding], imports: [ImportRecord] = []) {
        self.id = id
        self.date = date
        self.createdAt = createdAt
        self.note = note
        self.holdings = holdings
        self.imports = imports
    }

    public func holdings(in profiles: Set<UUID>?) -> [Holding] {
        guard let profiles else { return holdings }
        return holdings.filter { profiles.contains($0.profileID) }
    }

    public func total(in profiles: Set<UUID>? = nil) -> Double {
        holdings(in: profiles).reduce(0) { $0 + $1.value }
    }
}
