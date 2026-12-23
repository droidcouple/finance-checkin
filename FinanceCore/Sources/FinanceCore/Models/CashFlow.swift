import Foundation

/// Money moving into or out of a position. Used for XIRR and to separate
/// "new money" from "market growth" when comparing check-ins.
public struct CashFlow: Identifiable, Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case investment     // purchase, SIP, deposit, contribution
        case withdrawal     // redemption, sale, withdrawal, claim
        case income         // dividend payout, interest paid out
    }

    public var id: UUID
    public var key: HoldingKey
    public var date: Date
    /// Always positive; direction comes from `kind`.
    public var amount: Double
    public var kind: Kind
    public var units: Double?
    public var note: String?

    public init(id: UUID = UUID(), key: HoldingKey, date: Date, amount: Double, kind: Kind, units: Double? = nil, note: String? = nil) {
        self.id = id
        self.key = key
        self.date = date
        self.amount = abs(amount)
        self.kind = kind
        self.units = units
        self.note = note
    }

    /// Net money put in by the investor (+) or taken out (−).
    public var netInvested: Double {
        kind == .investment ? amount : -amount
    }

    /// Used to avoid recording the same transaction twice when overlapping statements are imported.
    public var fingerprint: String {
        let day = Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
        return "\(key)|\(day)|\(kind.rawValue)|\(String(format: "%.2f", amount))|\(units.map { String(format: "%.3f", $0) } ?? "-")"
    }
}
